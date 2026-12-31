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
      "quantity" => 2, "amount_cents" => 2000, "expires_at" => 15.minutes.from_now.utc.iso8601(6) },
      response.parsed_body)
    assert_equal Order.last, OrderKey.last.order
  end

  test "user_id in the body is ignored" do
    other = create(:user)
    key = new_key

    post_order key:, event_id: @event.id, user_id: other.id

    assert_response 201
    assert_equal @user.id, Order.last.user_id
    first = [ response.status, response.parsed_body ]

    post_order key:, event_id: @event.id

    assert_equal first, [ response.status, response.parsed_body ]
    assert_equal 1, Order.count
  end

  test "no or unknown token gets 401" do
    [ nil, "nope" ].each do |token|
      assert_no_changes -> { [ Order.count, @event.reload.tickets_remaining ] }, token.inspect do
        post_order key: new_key, event_id: @event.id, token:
      end

      assert_response 401, token.inspect
      assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
    end
  end

  test "new key, event sold out" do
    @event.update!(tickets_remaining: 0)

    assert_no_difference [ -> { Order.count }, -> { @event.reload.tickets_remaining } ] do
      post_order key: new_key, event_id: @event.id
    end

    assert_response 409
    assert_equal({ "error" => "sold_out" }, response.parsed_body)
  end

  test "new key, fewer tickets left than quantity" do
    @event.update!(tickets_remaining: 2)

    assert_no_difference [ -> { Order.count }, -> { @event.reload.tickets_remaining } ] do
      post_order key: new_key, event_id: @event.id, quantity: 3
    end

    assert_response 409
    assert_equal({ "error" => "sold_out" }, response.parsed_body)
  end

  test "new key, draft event" do
    draft = create(:event)

    assert_no_difference [ -> { Order.count }, -> { draft.reload.tickets_remaining } ] do
      post_order key: new_key, event_id: draft.id
    end

    assert_response 422
    assert_equal({ "error" => "event_not_available" }, response.parsed_body)
  end

  test "new key, event already started" do
    @event.update_columns(starts_at: 1.minute.ago)

    assert_no_difference [ -> { Order.count }, -> { @event.reload.tickets_remaining } ] do
      post_order key: new_key, event_id: @event.id
    end

    assert_response 422
    assert_equal({ "error" => "event_not_available" }, response.parsed_body)
  end

  test "invalid quantity" do
    [ 0, 11, nil, 2.5, "2" ].each do |quantity|
      assert_no_changes -> { [ Order.count, @event.reload.tickets_remaining ] }, quantity.inspect do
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
    assert_no_difference [ -> { Order.count }, -> { @event.reload.tickets_remaining } ] do
      post_order key: nil, event_id: @event.id
    end

    assert_response 400
  end

  test "same key and same body, retried" do
    key = new_key
    post_order key:, event_id: @event.id
    assert_response 201
    first = [ response.status, response.parsed_body ]

    assert_no_difference [ -> { Order.count }, -> { @event.reload.tickets_remaining } ] do
      post_order key:, event_id: @event.id
    end

    assert_equal first, [ response.status, response.parsed_body ]
  end

  test "same key, different body" do
    key = new_key
    other_event = create(:event, :published, name: "Play")
    post_order key:, event_id: @event.id
    assert_response 201

    assert_no_difference [ -> { Order.count }, -> { other_event.reload.tickets_remaining } ] do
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
    assert_equal [ @user.id, organizer.id ], [ first["user_id"], second["user_id"] ]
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
        [ a.value, b.value ]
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

  # GET /users/:user_id/orders?cursor=&per=

  test "index: first page, newest first" do
    oldest, middle, newest = create_user_orders(3)

    get_orders per: 2

    assert_response 200
    assert_equal [ newest.id, middle.id ], order_ids
    assert response.parsed_body["next_cursor"], "Expected a cursor to the next page"
    refute_includes order_ids, oldest.id
  end

  test "index: next page from the cursor" do
    oldest, = create_user_orders(3)
    get_orders per: 2

    get_orders per: 2, cursor: response.parsed_body["next_cursor"]

    assert_response 200
    assert_equal [ oldest.id ], order_ids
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
    Order.insert_all(101.times.map { |i| { event_id: @event.id, user_id: 1, created_at: now - i.seconds, updated_at: now } })

    get_orders per: 1000

    assert_equal 100, order_ids.size
  end

  test "index: only the user's own orders" do
    mine = create_user_orders(2)
    create_user_orders(2, user_id: 2)

    get_orders

    assert_equal mine.map(&:id).sort, order_ids.sort
  end

  test "index: orders with the same created_at split across pages" do
    3.times { create_user_orders(1, user_id: 2) }
    expected_ids = Order.where(user_id: 2).order(created_at: :desc, id: :desc).pluck(:id)
    collect_ids = []
    params = { per: 2 }
    next_cursor = nil
    loop do
      params[:cursor] = next_cursor if next_cursor
      get_orders(user_id: 2, **params)
      collect_ids += order_ids
      next_cursor = response.parsed_body["next_cursor"]
      break if next_cursor.nil?
    end

    assert_equal expected_ids, collect_ids
  end

  test "index: orders a microsecond apart split across pages" do
    start = Time.utc(2026, 12, 1)
    newer = create(:order, event: @event, created_at: start + 0.000001r)
    older = create(:order, event: @event, created_at: start)

    get_orders per: 1
    assert_equal [ newer.id ], order_ids

    get_orders per: 1, cursor: response.parsed_body["next_cursor"]
    assert_equal [ older.id ], order_ids
    assert_nil response.parsed_body["next_cursor"]
  end

  test "index: order fields" do
    order = create(:order, event: @event, status: "paid", amount_cents: 500,
      created_at: Time.utc(2026, 12, 1, 10, 0, 0.123456r))

    get_orders

    assert_equal({ "id" => order.id, "user_id" => 1, "event_id" => @event.id, "status" => "paid",
      "amount_cents" => 500, "created_at" => "2026-12-01T10:00:00.123456Z" },
      response.parsed_body["orders"].first)
  end

  test "index: tampered cursor" do
    create_user_orders(3)
    get_orders per: 2

    get_orders per: 2, cursor: response.parsed_body["next_cursor"] + "x"

    assert_response 400
    assert_equal({ "error" => "invalid_cursor" }, response.parsed_body)
  end

  test "index: cursor from another user" do
    create_user_orders(3, user_id: 2)
    get_orders user_id: 2, per: 2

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

    assert_no_difference [ -> { Order.count }, -> { @event.reload.tickets_remaining } ] do
      post_order key: new_key, event_id: @event.id
    end

    assert_response 422
    assert_equal({ "error" => "event_cancelled" }, response.parsed_body)
  end

  test "index: a cursor in the pre-refactor format still pages" do
    oldest, middle, _newest = create_user_orders(3)
    cursor = Rails.application.message_verifier(:orders_cursor)
      .generate([ "1", middle.reload.created_at.utc.iso8601(6), middle.id ])

    get_orders(per: 2, cursor:)

    assert_response 200
    assert_equal [ oldest.id ], order_ids
    assert_nil response.parsed_body["next_cursor"]
  end

  test "index: blank per and cursor mean the first page" do
    create_user_orders(11)

    get_orders per: "", cursor: ""

    assert_response 200
    assert_equal 10, order_ids.size
    assert response.parsed_body["next_cursor"], "Expected a cursor to the next page"
  end

  test "index: non-string cursor gets invalid_cursor" do
    get_orders cursor: [ "x" ]

    assert_response 400
    assert_equal({ "error" => "invalid_cursor" }, response.parsed_body)
  end

  test "index: bad per wins over bad cursor" do
    get_orders per: "0", cursor: "nope"

    assert_response 400
    assert_equal({ "error" => "invalid_per_page" }, response.parsed_body)
  end

  private

  def new_key = SecureRandom.uuid

  # Oldest first, one minute apart.
  def create_user_orders(count, user_id: 1, start: Time.utc(2026, 12, 1))
    count.times.map { |i| create(:order, event: @event, user_id:, created_at: start + i.minutes) }
  end

  def get_orders(user_id: 1, **params) = get("/users/#{user_id}/orders", params:)

  def order_ids = response.parsed_body["orders"].map { _1["id"] }

  # A nil quantity or token is left out of the request.
  def post_order(key:, event_id:, quantity: 1, token: @token, session: self, **extra)
    headers = { "Idempotency-Key" => key, "Authorization" => token && "Bearer #{token}" }.compact
    session.post "/orders", params: { event_id:, quantity:, **extra }.compact, headers:, as: :json
    [ session.response.status, session.response.body.presence && session.response.parsed_body ]
  end
end
