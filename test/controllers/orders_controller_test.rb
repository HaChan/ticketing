require "test_helper"
require "minitest/mock"

class OrdersControllerTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  setup do
    @event = create(:event, :published)
    @user = create(:user)
    @token = create(:session, user: @user).token
  end

  teardown do
    OrderKey.delete_all
    OrphanedPayment.delete_all
    Order.delete_all
    Event.delete_all
    Session.delete_all
    User.delete_all
  end

  test "new key, purchase holds tickets on a pending order" do
    freeze_time

    assert_difference -> { Order.count } => 1, -> { @event.reload.tickets_remaining } => -2 do
      post_order key: new_key, event_id: @event.id, quantity: 2
    end

    assert_response 201
    assert_equal({ "id" => Order.last.id, "event_id" => @event.id, "user_id" => @user.id, "status" => "pending",
      "quantity" => 2, "amount_cents" => 2000, "expires_at" => 15.minutes.from_now.utc.iso8601(6), },
      response.parsed_body,)
    assert_equal Order.last, OrderKey.last.order
  end

  test "user_id in the body is ignored" do
    other = create(:user)
    key = new_key

    post_order key:, event_id: @event.id, user_id: other.id

    assert_response 201
    assert_equal @user.id, Order.last.user_id
    first = [response.status, response.parsed_body]

    post_order key:, event_id: @event.id

    assert_equal first, [response.status, response.parsed_body]
    assert_equal 1, Order.count
  end

  test "no or unknown token gets 401" do
    [nil, "nope"].each do |token|
      assert_no_changes -> { [Order.count, @event.reload.tickets_remaining] }, token.inspect do
        post_order key: new_key, event_id: @event.id, token:
      end

      assert_response 401, token.inspect
      assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
    end
  end

  test "new key, event sold out" do
    @event.update!(tickets_remaining: 0)

    assert_no_difference [-> { Order.count }, -> { @event.reload.tickets_remaining }] do
      post_order key: new_key, event_id: @event.id
    end

    assert_response 409
    assert_equal({ "error" => "sold_out" }, response.parsed_body)
  end

  test "new key, fewer tickets left than quantity" do
    @event.update!(tickets_remaining: 2)

    assert_no_difference [-> { Order.count }, -> { @event.reload.tickets_remaining }] do
      post_order key: new_key, event_id: @event.id, quantity: 3
    end

    assert_response 409
    assert_equal({ "error" => "sold_out" }, response.parsed_body)
  end

  test "new key, draft event" do
    draft = create(:event)

    assert_no_difference [-> { Order.count }, -> { draft.reload.tickets_remaining }] do
      post_order key: new_key, event_id: draft.id
    end

    assert_response 422
    assert_equal({ "error" => "event_not_available" }, response.parsed_body)
  end

  test "new key, event already started" do
    @event.update_columns(starts_at: 1.minute.ago)

    assert_no_difference [-> { Order.count }, -> { @event.reload.tickets_remaining }] do
      post_order key: new_key, event_id: @event.id
    end

    assert_response 422
    assert_equal({ "error" => "event_not_available" }, response.parsed_body)
  end

  test "invalid quantity" do
    [0, 11, nil, 2.5, "2"].each do |quantity|
      assert_no_changes -> { [Order.count, @event.reload.tickets_remaining] }, quantity.inspect do
        post_order key: new_key, event_id: @event.id, quantity:
      end

      assert_response 422, quantity.inspect
      assert_equal({ "error" => "invalid_quantity" }, response.parsed_body, quantity.inspect)
    end
  end

  test "new key, unknown event" do
    assert_no_difference -> { Order.count } do
      post_order key: new_key, event_id: 0
    end

    assert_response 404
  end

  test "missing Idempotency-Key header" do
    assert_no_difference [-> { Order.count }, -> { @event.reload.tickets_remaining }] do
      post_order key: nil, event_id: @event.id
    end

    assert_response 400
  end

  test "same key and same body, retried" do
    key = new_key
    post_order key:, event_id: @event.id
    assert_response 201
    first = [response.status, response.parsed_body]

    assert_no_difference [-> { Order.count }, -> { @event.reload.tickets_remaining }] do
      post_order key:, event_id: @event.id
    end

    assert_equal first, [response.status, response.parsed_body]
  end

  test "same key, different body" do
    key = new_key
    other_event = create(:event, :published, name: "Play")
    post_order key:, event_id: @event.id
    assert_response 201

    assert_no_difference [-> { Order.count }, -> { other_event.reload.tickets_remaining }] do
      post_order key:, event_id: other_event.id
    end

    assert_response 422
  end

  test "same key, different quantity" do
    key = new_key
    post_order key:, event_id: @event.id, quantity: 1
    assert_response 201

    post_order key:, event_id: @event.id, quantity: 2

    assert_response 422
    assert_equal 1, Order.count
    assert_equal 9, @event.reload.tickets_remaining
  end

  test "same key from two users makes two orders" do
    organizer = create(:user, :organizer)
    organizer_token = create(:session, user: organizer).token
    key = new_key

    post_order key:, event_id: @event.id
    assert_response 201
    first = response.parsed_body

    post_order key:, event_id: @event.id, token: organizer_token
    assert_response 201
    second = response.parsed_body

    refute_equal first["id"], second["id"]
    assert_equal [@user.id, organizer.id], [first["user_id"], second["user_id"]]
    assert_equal 2, Order.count
    assert_equal 8, @event.reload.tickets_remaining
  end

  test "same key, two requests at the same time" do
    key = new_key
    first, second = 2.times.map { open_session }
    paused = Concurrent::Event.new
    resume = Concurrent::Event.new
    original = PurchaseTicket.method(:call)
    pause_after_read = ->(**args) { original.(**args, after_read: -> { paused.set; resume.wait(5) }) }

    results = PurchaseTicket.stub(:call, pause_after_read) do
      ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
        a = Thread.new { post_order(key:, event_id: @event.id, session: first) }
        assert paused.wait(5), "Request A never reached PurchaseTicket"
        b = Thread.new { post_order(key:, event_id: @event.id, session: second) }
        sleep 0.2
        resume.set
        [a.value, b.value]
      end
    end

    assert_equal 201, results[0][0]
    assert_equal results[0], results[1]
    assert_equal 1, Order.count
    assert_equal 9, @event.reload.tickets_remaining
  end

  test "create allows 10 requests a minute per user, replays included, then 429" do
    organizer_token = create(:session, user: create(:user, :organizer)).token
    freeze_time
    key = new_key

    10.times do
      post_order key:, event_id: @event.id
      assert_response 201
    end
    assert_equal 1, Order.count

    limited_key = new_key
    post_order key: limited_key, event_id: @event.id

    assert_response 429
    assert_equal({ "error" => "rate_limited" }, response.parsed_body)
    assert_equal 1, Order.count

    post_order key: limited_key, event_id: @event.id, token: organizer_token
    assert_response 201

    travel 1.minute + 1.second
    post_order key: new_key, event_id: @event.id
    assert_response 201
  end

  # GET /orders?cursor=&per=

  test "index: first page, newest first" do
    oldest, middle, newest = create_user_orders(3)

    get_orders per: 2

    assert_response 200
    assert_equal [newest.id, middle.id], order_ids
    assert response.parsed_body["next_cursor"], "Expected a cursor to the next page"
    refute_includes order_ids, oldest.id
  end

  test "index: next page from the cursor" do
    oldest, = create_user_orders(3)
    get_orders per: 2

    get_orders per: 2, cursor: response.parsed_body["next_cursor"]

    assert_response 200
    assert_equal [oldest.id], order_ids
    assert_nil response.parsed_body["next_cursor"]
  end

  test "index: last page has no next cursor" do
    create_user_orders(2)

    get_orders per: 2

    assert_equal 2, order_ids.size
    assert_nil response.parsed_body["next_cursor"], "Exactly per orders left means no next page"
  end

  test "index: per sets the page size" do
    create_user_orders(5)

    get_orders per: 3

    assert_equal 3, order_ids.size
  end

  test "index: per is capped at 100" do
    now = Time.current
    Order.insert_all(101.times.map { |i| { event_id: @event.id, user_id: @user.id, created_at: now - i.seconds, updated_at: now } })

    get_orders per: 1000

    assert_equal 100, order_ids.size
  end

  test "index: only the user's own orders" do
    mine = create_user_orders(2)
    create_user_orders(2, user_id: create(:user).id)

    get_orders

    assert_equal mine.map(&:id).sort, order_ids.sort
  end

  test "index: orders with the same created_at split across pages" do
    3.times { create_user_orders(1) }
    expected_ids = Order.where(user_id: @user.id).order(created_at: :desc, id: :desc).pluck(:id)
    collect_ids = []
    params = { per: 2 }
    next_cursor = nil
    loop do
      params[:cursor] = next_cursor if next_cursor
      get_orders(**params)
      collect_ids += order_ids
      next_cursor = response.parsed_body["next_cursor"]
      break if next_cursor.nil?
    end

    assert_equal expected_ids, collect_ids
  end

  test "index: orders a microsecond apart split across pages" do
    start = Time.utc(2026, 12, 1)
    newer = create(:order, event: @event, user_id: @user.id, created_at: start + 0.000001r)
    older = create(:order, event: @event, user_id: @user.id, created_at: start)

    get_orders per: 1
    assert_equal [newer.id], order_ids

    get_orders per: 1, cursor: response.parsed_body["next_cursor"]
    assert_equal [older.id], order_ids
    assert_nil response.parsed_body["next_cursor"]
  end

  test "index: order fields" do
    order = create(:order, event: @event, user_id: @user.id, status: "paid", amount_cents: 500,
      created_at: Time.utc(2026, 12, 1, 10, 0, 0.123456r),)

    get_orders

    assert_equal({ "id" => order.id, "user_id" => @user.id, "event_id" => @event.id, "status" => "paid",
      "amount_cents" => 500, "created_at" => "2026-12-01T10:00:00.123456Z", },
      response.parsed_body["orders"].first,)
  end

  test "index: tampered cursor" do
    create_user_orders(3)
    get_orders per: 2

    get_orders per: 2, cursor: response.parsed_body["next_cursor"] + "x"

    assert_response 400
    assert_equal({ "error" => "invalid_cursor" }, response.parsed_body)
  end

  test "index: cursor from another user" do
    other = create(:user)
    create_user_orders(3, user_id: other.id)
    get_orders token: create(:session, user: other).token, per: 2

    get_orders per: 2, cursor: response.parsed_body["next_cursor"]

    assert_response 400
    assert_equal({ "error" => "invalid_cursor" }, response.parsed_body)
  end

  test "index: invalid per" do
    get_orders per: 0
    assert_response 400
    assert_equal({ "error" => "invalid_per_page" }, response.parsed_body)

    get_orders per: "abc"
    assert_response 400
    assert_equal({ "error" => "invalid_per_page" }, response.parsed_body)
  end

  test "new key, cancelled event" do
    @event.update_columns(status: "cancelled")

    assert_no_difference [-> { Order.count }, -> { @event.reload.tickets_remaining }] do
      post_order key: new_key, event_id: @event.id
    end

    assert_response 422
    assert_equal({ "error" => "event_cancelled" }, response.parsed_body)
  end

  test "index: blank per and cursor mean the first page" do
    create_user_orders(11)

    get_orders per: "", cursor: ""

    assert_response 200
    assert_equal 10, order_ids.size
    assert response.parsed_body["next_cursor"], "Expected a cursor to the next page"
  end

  test "index: non-string cursor gets invalid_cursor" do
    get_orders cursor: ["x"]

    assert_response 400
    assert_equal({ "error" => "invalid_cursor" }, response.parsed_body)
  end

  test "index: bad per wins over bad cursor" do
    get_orders per: "0", cursor: "nope"

    assert_response 400
    assert_equal({ "error" => "invalid_per_page" }, response.parsed_body)
  end

  test "index: no or unknown token gets 401" do
    create_user_orders(1)

    [nil, "nope"].each do |token|
      get_orders(token:)

      assert_response 401, token.inspect
      assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
    end
  end

  test "index: the old /users/:user_id/orders URL is gone" do
    create_user_orders(1)

    get "/users/#{@user.id}/orders", headers: { "Authorization" => "Bearer #{@token}" }

    assert_response 404
  end

  test "index: lists in a fixed number of queries" do
    [@event, create(:event, :published)].each { |event| create_list(:order, 2, event:, user_id: @user.id) }

    # session lookup, user load, orders page
    assert_queries_count(3) { get_orders }

    assert_response 200
    assert_equal 4, order_ids.size
  end

  # GET /orders/:id

  test "show: the buyer's own order" do
    order = create(:order, event: @event, user_id: @user.id, status: "paid", quantity: 2, amount_cents: 500,
      created_at: Time.utc(2026, 12, 1, 10, 0, 0.123456r), expires_at: Time.utc(2026, 12, 1, 10, 15, 0.123456r),
      paid_at: Time.utc(2026, 12, 1, 10, 5, 0.654321r),)

    get_order order

    assert_response 200
    assert_equal({ "id" => order.id, "user_id" => @user.id, "event_id" => @event.id, "status" => "paid",
      "amount_cents" => 500, "created_at" => "2026-12-01T10:00:00.123456Z", "quantity" => 2,
      "expires_at" => "2026-12-01T10:15:00.123456Z", "paid_at" => "2026-12-01T10:05:00.654321Z",
      "cancelled_at" => nil, "refunded_at" => nil, }, response.parsed_body,)
  end

  test "show: another buyer's order or an unknown id gets 404" do
    get_order create_pending_order
    assert_response 200

    other = create(:order, event: @event, user_id: create(:user).id)

    [other, 0].each do |order|
      get_order order

      assert_response 404, order.inspect
    end
  end

  test "show: no or unknown token gets 401" do
    order = create_pending_order

    [nil, "nope"].each do |token|
      get_order(order, token:)

      assert_response 401, token.inspect
      assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
    end
  end

  test "show: an organizer sees their own order but not a buyer's order on their event" do
    organizer = create(:user, :organizer)
    token = create(:session, user: organizer).token
    event = create(:event, :published, organizer:)
    own = create(:order, event:, user_id: organizer.id)
    buyers = create(:order, event:, user_id: @user.id)

    get_order(own, token:)
    assert_response 200

    get_order(buyers, token:)
    assert_response 404
  end

  # POST /orders/:id/pay

  test "pay: tok_ok pays the order" do
    freeze_time
    order = create_pending_order(quantity: 2)

    assert_no_changes -> { @event.reload.tickets_remaining } do
      post_pay order
    end

    assert_response 200
    assert order.reload.payment_ref.present?, "Expected a payment_ref"
    assert_equal({
      "id" => order.id, "status" => "paid", "paid_at" => Time.current.utc.iso8601(6), "payment_ref" => order.payment_ref,
    }, response.parsed_body,)
  end

  test "pay: a paid order with no paid_at answers 200" do
    order = create_pending_order(status: "paid")

    post_pay order

    assert_response 200
    assert_equal(
      { "id" => order.id, "status" => "paid", "paid_at" => nil, "payment_ref" => nil },
      response.parsed_body,
    )
  end

  test "pay: already paid answers 200 with the same body and no charge" do
    order = create_pending_order
    post_pay order
    assert_response 200
    first = response.parsed_body

    PaymentGateway::Fake.stub(:charge, ->(**) { raise "charged a paid order" }) do
      ["tok_declined", nil].each do |token|
        post_pay(order, token:)

        assert_response 200, token.inspect
        assert_equal first, response.parsed_body, token.inspect
      end
    end
  end

  test "pay: declined or unknown token gets 402" do
    order = create_pending_order

    ["tok_declined", "tok_whatever"].each do |token|
      post_pay(order, token:)

      assert_response 402, token
      assert_equal({ "error" => "payment_declined" }, response.parsed_body, token)
      assert_equal ["pending", nil], [order.reload.status, order.paid_at], token
    end
  end

  test "pay: gateway error gets 503" do
    order = create_pending_order

    post_pay order, token: "tok_error"

    assert_response 503
    assert_equal({ "error" => "payment_unavailable" }, response.parsed_body)
    assert_equal "pending", order.reload.status
  end

  test "pay: missing, blank or non-string token gets 422" do
    order = create_pending_order

    PaymentGateway::Fake.stub(:charge, ->(**) { raise "charged without a token" }) do
      [nil, "", ["tok_ok"]].each do |token|
        post_pay(order, token:)

        assert_response 422, token.inspect
        assert_equal({ "error" => "invalid_payment_token" }, response.parsed_body, token.inspect)
        assert_equal "pending", order.reload.status, token.inspect
      end
    end
  end

  test "pay: cancelled, expired or refunded order gets 409" do
    PaymentGateway::Fake.stub(:charge, ->(**) { raise "charged an unpayable order" }) do
      %w[cancelled expired refunded].each do |status|
        order = create_pending_order(status:)

        post_pay order

        assert_response 409, status
        assert_equal({ "error" => "order_not_payable" }, response.parsed_body, status)
        assert_equal status, order.reload.status
      end
    end
  end

  test "pay: pending order past expires_at gets 409 and no charge" do
    order = create_pending_order(expires_at: 1.second.ago)

    PaymentGateway::Fake.stub(:charge, ->(**) { raise "charged an expired order" }) do
      post_pay order
    end

    assert_response 409
    assert_equal({ "error" => "order_not_payable" }, response.parsed_body)
    assert_equal "pending", order.reload.status
  end

  test "pay: pending order on a cancelled event gets 409" do
    order = create_pending_order
    @event.update_columns(status: "cancelled")

    PaymentGateway::Fake.stub(:charge, ->(**) { raise "charged for a cancelled event" }) do
      post_pay order
    end

    assert_response 409
    assert_equal({ "error" => "order_not_payable" }, response.parsed_body)
    assert_equal "pending", order.reload.status
  end

  test "pay: pending order on a started event can still be paid" do
    order = create_pending_order
    @event.update_columns(starts_at: 1.minute.ago)

    post_pay order

    assert_response 200
    assert_equal "paid", order.reload.status
  end

  test "pay: another buyer's order or an unknown id gets 404" do
    post_pay create_pending_order
    assert_response 200, "control: the buyer's own order is payable"
    other = create_pending_order(user_id: create(:user).id)

    [other, 0].each do |order|
      post_pay order

      assert_response 404, order.inspect
    end
    assert_equal "pending", other.reload.status
  end

  test "pay: no or unknown auth token gets 401" do
    order = create_pending_order

    [nil, "nope"].each do |auth|
      post_pay(order, auth:)

      assert_response 401, auth.inspect
      assert_equal({ "error" => "unauthorized" }, response.parsed_body, auth.inspect)
    end
    assert_equal "pending", order.reload.status
  end

  test "pay: an organizer pays their own order" do
    organizer = create(:user, :organizer)
    order = create_pending_order(user_id: organizer.id)

    post_pay order, auth: create(:session, user: organizer).token

    assert_response 200
    assert_equal "paid", order.reload.status
  end

  test "pay: order expired during the charge gets 409 and records the orphan" do
    order = create_pending_order
    expire_then_charge = ->(**) do
      Order.where(id: order.id, status: "pending").update_all(status: "expired")
      "ref_lost"
    end

    PaymentGateway::Fake.stub(:charge, expire_then_charge) do
      post_pay order
    end

    assert_response 409
    assert_equal({ "error" => "order_not_payable" }, response.parsed_body)
    assert_equal "expired", order.reload.status
    assert_equal [[order.id, "ref_lost"]], OrphanedPayment.pluck(:order_id, :payment_ref)
  end

  # POST /orders/:id/cancel

  test "cancel: pending order is cancelled and its tickets go back" do
    freeze_time
    @event.update!(tickets_remaining: 5)
    order = create_pending_order(quantity: 2)

    post_cancel order

    assert_response 200
    assert_equal(
      { "id" => order.id, "status" => "cancelled", "cancelled_at" => Time.current.utc.iso8601(6) },
      response.parsed_body,
    )
    assert_equal Time.current, order.reload.cancelled_at
    assert_equal 7, @event.reload.tickets_remaining
  end

  test "cancel: repeat cancel gets 409 and releases once" do
    @event.update!(tickets_remaining: 5)
    order = create_pending_order(quantity: 2)
    post_cancel order
    assert_response 200
    cancelled_at = order.reload.cancelled_at

    travel 1.second
    post_cancel order

    assert_response 409
    assert_equal({ "error" => "order_not_cancellable" }, response.parsed_body)
    assert_equal cancelled_at, order.reload.cancelled_at
    assert_equal 7, @event.reload.tickets_remaining
  end

  test "cancel: paid, expired or refunded order gets 409 and keeps its tickets" do
    @event.update!(tickets_remaining: 5)

    %w[paid expired refunded].each do |status|
      order = create_pending_order(status:, quantity: 2)

      post_cancel order

      assert_response 409, status
      assert_equal({ "error" => "order_not_cancellable" }, response.parsed_body, status)
      assert_equal status, order.reload.status
      assert_nil order.cancelled_at, status
      assert_equal 5, @event.reload.tickets_remaining, status
    end
  end

  test "cancel: pending order past expires_at or on a cancelled event can still be cancelled" do
    @event.update!(tickets_remaining: 5)
    cancelled_event = create(:event, :published, tickets_remaining: 5)
    cancelled_event.update_columns(status: "cancelled")
    overdue = create_pending_order(quantity: 2, expires_at: 1.second.ago)
    orphaned = create(:order, event: cancelled_event, user_id: @user.id, quantity: 2)

    [overdue, orphaned].each do |order|
      post_cancel order

      assert_response 200, order.inspect
      assert_equal "cancelled", order.reload.status
      assert_equal 7, order.event.reload.tickets_remaining
    end
  end

  test "cancel: another buyer's order or an unknown id gets 404" do
    post_cancel create_pending_order
    assert_response 200, "control: the buyer's own order is cancellable"
    @event.update!(tickets_remaining: 5)
    other = create_pending_order(user_id: create(:user).id, quantity: 2)

    [other, 0].each do |order|
      post_cancel order

      assert_response 404, order.inspect
    end
    assert_equal "pending", other.reload.status
    assert_equal 5, @event.reload.tickets_remaining
  end

  test "cancel: no or unknown auth token gets 401" do
    order = create_pending_order

    [nil, "nope"].each do |auth|
      post_cancel(order, auth:)

      assert_response 401, auth.inspect
      assert_equal({ "error" => "unauthorized" }, response.parsed_body, auth.inspect)
    end
    assert_equal "pending", order.reload.status
  end

  test "cancel: an organizer cancels their own order" do
    organizer = create(:user, :organizer)
    order = create_pending_order(user_id: organizer.id)

    post_cancel order, auth: create(:session, user: organizer).token

    assert_response 200
    assert_equal "cancelled", order.reload.status
  end

  test "refund: paid order before the event starts is refunded and its tickets go back" do
    freeze_time
    @event.update!(tickets_remaining: 5)
    order = create_pending_order(status: "paid", quantity: 2, payment_ref: "ref_1")
    refs = []

    PaymentGateway::Fake.stub(:refund, ->(ref) { refs << ref }) { post_refund order }

    assert_response 200
    assert_equal({ "id" => order.id, "status" => "refunded", "refunded_at" => Time.current.utc.iso8601(6) },
      response.parsed_body,)
    assert_equal ["ref_1"], refs
    order.reload
    assert_equal [Time.current, Time.current], [order.refunded_at, order.refund_started_at]
    assert_equal 7, @event.reload.tickets_remaining
  end

  test "refund: an already refunded order answers 200 with the same body and no second gateway call" do
    @event.update!(tickets_remaining: 5)
    order = create_pending_order(status: "paid", quantity: 2, payment_ref: "ref_1")
    refs = []

    first, second = PaymentGateway::Fake.stub(:refund, ->(ref) { refs << ref }) do
      2.times.map do
        post_refund order
        assert_response 200
        response.parsed_body
      end
    end

    assert_equal first, second
    assert_equal ["ref_1"], refs
    assert_equal 7, @event.reload.tickets_remaining
  end

  test "refund: an order refunded before refunded_at existed answers 200 with a null refunded_at" do
    order = create_pending_order(status: "refunded", payment_ref: "ref_1")

    post_refund order

    assert_response 200
    assert_equal({ "id" => order.id, "status" => "refunded", "refunded_at" => nil }, response.parsed_body)
  end

  test "refund: pending, cancelled or expired order gets 409 and keeps its tickets" do
    @event.update!(tickets_remaining: 5)
    refs = []

    %w[pending cancelled expired].each do |status|
      order = create_pending_order(status:, payment_ref: "ref_1")

      PaymentGateway::Fake.stub(:refund, ->(ref) { refs << ref }) { post_refund order }

      assert_response 409, status
      assert_equal({ "error" => "order_not_refundable" }, response.parsed_body, status)
      order.reload
      assert_equal [status, nil, nil], [order.status, order.refunded_at, order.refund_started_at], status
      assert_equal 5, @event.reload.tickets_remaining, status
    end
    assert_empty refs
  end

  test "refund: paid order on an event that has started gets 409, whether or not the event is cancelled" do
    freeze_time
    order = create_pending_order(status: "paid", payment_ref: "ref_1")
    refs = []

    ["published", "cancelled"].product([1.minute.ago, Time.current]).each do |status, starts_at|
      label = "#{status} #{starts_at}"
      @event.update_columns(status:, starts_at:, tickets_remaining: 5)

      PaymentGateway::Fake.stub(:refund, ->(ref) { refs << ref }) { post_refund order }

      assert_response 409, label
      assert_equal({ "error" => "order_not_refundable" }, response.parsed_body, label)
      order.reload
      assert_equal ["paid", nil], [order.status, order.refund_started_at], label
      assert_equal 5, @event.reload.tickets_remaining, label
    end
    assert_empty refs
  end

  test "refund: gateway unavailable gets 503, the order stays paid and the refund stays started" do
    @event.update!(tickets_remaining: 5)
    order = create_pending_order(status: "paid", quantity: 2, payment_ref: "ref_1")

    PaymentGateway::Fake.stub(:refund, ->(_) { raise PaymentGateway::Unavailable }) { post_refund order }

    assert_response 503
    assert_equal({ "error" => "payment_unavailable" }, response.parsed_body)
    order.reload
    assert_equal ["paid", nil], [order.status, order.refunded_at]
    assert_not_nil order.refund_started_at
    assert_equal 5, @event.reload.tickets_remaining
  end

  test "refund: a started refund finishes on retry even after the event starts" do
    @event.update!(tickets_remaining: 5)
    order = create_pending_order(status: "paid", quantity: 2, payment_ref: "ref_1")
    PaymentGateway::Fake.stub(:refund, ->(_) { raise PaymentGateway::Unavailable }) { post_refund order }
    assert_response 503
    @event.update_columns(starts_at: 1.minute.ago)
    refs = []

    PaymentGateway::Fake.stub(:refund, ->(ref) { refs << ref }) { post_refund order }

    assert_response 200
    assert_equal "refunded", response.parsed_body["status"]
    assert_equal "refunded", order.reload.status
    assert_equal 7, @event.reload.tickets_remaining
    assert_equal ["ref_1"], refs
  end

  test "refund: gateway declines gets 409 refund_failed, records the reason, and a repeat doesn't call the gateway" do
    @event.update!(tickets_remaining: 5)
    order = create_pending_order(status: "paid", quantity: 2, payment_ref: "ref_1")
    refs = []
    decline = ->(ref) do
      refs << ref
      raise PaymentGateway::Declined, "charge disputed"
    end

    PaymentGateway::Fake.stub(:refund, decline) do
      2.times do
        post_refund order

        assert_response 409
        assert_equal({ "error" => "refund_failed" }, response.parsed_body)
      end
    end

    order.reload
    assert_equal ["paid", "charge disputed"], [order.status, order.refund_error]
    assert_equal 5, @event.reload.tickets_remaining
    assert_equal ["ref_1"], refs
  end

  test "refund: another buyer's order or an unknown id gets 404" do
    post_refund create_pending_order(status: "paid", payment_ref: "ref_1")
    assert_response 200, "control: the buyer's own order is refundable"
    other = create_pending_order(user_id: create(:user).id, status: "paid", payment_ref: "ref_2")

    [other, 0].each do |order|
      post_refund order

      assert_response 404, order.inspect
    end
    other.reload
    assert_equal ["paid", nil], [other.status, other.refund_started_at]
  end

  test "refund: no or unknown auth token gets 401" do
    order = create_pending_order(status: "paid", payment_ref: "ref_1")

    [nil, "nope"].each do |auth|
      post_refund(order, auth:)

      assert_response 401, auth.inspect
      assert_equal({ "error" => "unauthorized" }, response.parsed_body, auth.inspect)
    end
    assert_equal "paid", order.reload.status
  end

  private

  def new_key = SecureRandom.uuid

  def create_pending_order(**attributes)
    create(:order, event: @event, user_id: @user.id, **attributes)
  end

  # order is an Order or a raw id. A nil token or auth is left out of the request.
  def post_pay(order, token: "tok_ok", auth: @token)
    headers = { "Authorization" => auth && "Bearer #{auth}" }.compact
    post "/orders/#{order.try(:id) || order}/pay", params: { payment_token: token }.compact, headers:, as: :json
  end

  def post_cancel(order, auth: @token)
    headers = { "Authorization" => auth && "Bearer #{auth}" }.compact
    post "/orders/#{order.try(:id) || order}/cancel", headers:, as: :json
  end

  def post_refund(order, auth: @token)
    headers = { "Authorization" => auth && "Bearer #{auth}" }.compact
    post "/orders/#{order.try(:id) || order}/refund", headers:, as: :json
  end

  # Oldest first, one minute apart.
  def create_user_orders(count, user_id: @user.id, start: Time.utc(2026, 12, 1))
    count.times.map { |i| create(:order, event: @event, user_id:, created_at: start + i.minutes) }
  end

  def get_orders(token: @token, **params)
    get "/orders", params:, headers: { "Authorization" => token && "Bearer #{token}" }.compact
  end

  # order is an Order or a raw id.
  def get_order(order, token: @token)
    get "/orders/#{order.try(:id) || order}", headers: { "Authorization" => token && "Bearer #{token}" }.compact
  end

  def order_ids = response.parsed_body["orders"].map { _1["id"] }

  # A nil quantity or token is left out of the request.
  def post_order(key:, event_id:, quantity: 1, token: @token, session: self, **extra)
    headers = { "Idempotency-Key" => key, "Authorization" => token && "Bearer #{token}" }.compact
    session.post "/orders", params: { event_id:, quantity:, **extra }.compact, headers:, as: :json
    [session.response.status, session.response.body.presence && session.response.parsed_body]
  end
end
