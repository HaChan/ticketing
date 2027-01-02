require "test_helper"

class EventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    # daily_revenue's window is relative to "now", so pin it.
    travel_to Time.zone.local(2026, 12, 28, 12)
    @event = create(:event)
  end

  test "returns every day of the last 30 days, zero-filled" do
    get_report

    assert_response 200
    expected_days = (Date.new(2026, 11, 28)..Date.new(2026, 12, 28)).map(&:iso8601)
    assert_equal expected_days, response.parsed_body.keys
    assert response.parsed_body.values.all?(0), "Expected no revenue without orders"
  end

  test "sums paid orders per day" do
    create_order amount_cents: 500, at: 2.days.ago
    create_order amount_cents: 700, at: 2.days.ago
    create_order amount_cents: 300, at: Time.current

    get_report

    assert_equal 1200, response.parsed_body["2026-12-26"]
    assert_equal 300, response.parsed_body["2026-12-28"]
    assert_equal 0, response.parsed_body["2026-12-27"]
  end

  test "counts only paid orders of this event inside the window" do
    e = create(:event, name: "Misc")
    create_order amount_cents: 500, at: 1.days.ago
    create_order amount_cents: 700, at: 2.days.ago, event: e
    create_order amount_cents: 900, at: 31.days.ago
    create_order amount_cents: 1100, at: 3.days.ago, status: "pending"
    create_order amount_cents: 1100, at: 4.days.ago, status: "refunded"
    create_order amount_cents: 1300, at: 30.days.ago.beginning_of_day

    get_report

    assert_equal 500, response.parsed_body["2026-12-27"]
    assert_equal 0, response.parsed_body["2026-12-26"], "Order of other event shouldn't count"
    assert_equal 0, response.parsed_body["2026-12-25"], "Order with status pending shouldn't count"
    assert_equal 0, response.parsed_body["2026-12-24"], "Order with status refunded shouldn't count"
    assert_equal 1300, response.parsed_body["2026-11-28"], "Order at the window start should count"
    refute response.parsed_body.key?("2026-11-27"), "Days before the window shouldn't be reported"
  end

  test "unknown event" do
    token = create(:session, user: @event.organizer).token
    get "/events/0/sales_report", headers: { "Authorization" => "Bearer #{token}" }

    assert_response 404
  end

  test "unknown time zone" do
    get_report time_zone: "Mars/Olympus_Mons"

    assert_response 400
  end

  test "buckets orders by day in the requested time zone" do
    # Vietnam is UTC+7, so its window starts at 2026-11-28 00:00 ICT = 2026-11-27 17:00 UTC.
    create_order amount_cents: 500, at: Time.utc(2026, 12, 26, 20) # 2026-12-27 03:00 ICT
    create_order amount_cents: 700, at: Time.utc(2026, 11, 27, 18) # 2026-11-28 01:00 ICT, inside
    create_order amount_cents: 900, at: Time.utc(2026, 11, 27, 16) # 2026-11-27 23:00 ICT, outside

    get_report time_zone: "Asia/Ho_Chi_Minh"

    assert_response 200
    assert_equal 500, response.parsed_body["2026-12-27"], "Order should land on its Vietnam day"
    assert_equal 0, response.parsed_body["2026-12-26"], "Order shouldn't land on its UTC day"
    assert_equal 700, response.parsed_body["2026-11-28"], "Order after the Vietnam window start should count"
    refute response.parsed_body.key?("2026-11-27"), "Days before the Vietnam window shouldn't be reported"
  end

  test "organizer creates a draft event with tickets_remaining = capacity" do
    org = create(:user, :organizer)
    other = create(:user, :organizer)
    params = valid_params.merge(starts_at: "2027-01-15T19:30:00.123456+07:00", time_zone: "Asia/Ho_Chi_Minh",
      price_cents: 0, capacity: 100,)

    assert_difference -> { Event.count }, 1 do
      post_event params.merge(status: "published", tickets_remaining: 5, organizer_id: other.id),
        token: create(:session, user: org).token

      assert_response 201
    end

    assert_equal({
      "id" => Event.last.id, "organizer_id" => org.id, "name" => params[:name], "description" => params[:description],
      "venue" => params[:venue], "starts_at" => "2027-01-15T12:30:00.123456Z", "time_zone" => "Asia/Ho_Chi_Minh",
      "price_cents" => 0, "capacity" => 100, "tickets_remaining" => 100, "status" => "draft",
    }, response.parsed_body,)
  end

  test "missing, unknown or expired token gets 401" do
    expired = create(:session, user: create(:user, :organizer)).token

    assert_no_difference -> { Event.count } do
      [nil, "nope"].each do |token|
        post_event valid_params, token: token

        assert_response 401, token.inspect
        assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
      end

      travel 30.days + 1.minute
      post_event valid_params, token: expired

      assert_response 401
      assert_equal({ "error" => "unauthorized" }, response.parsed_body)
    end
  end

  test "buyer gets 403 forbidden" do
    token = create(:session, user: create(:user)).token

    assert_no_difference -> { Event.count } do
      post_event valid_params, token: token
    end

    assert_response 403
    assert_equal({ "error" => "forbidden" }, response.parsed_body)
  end

  test "invalid or missing field gets 422 invalid_<field>" do
    token = create(:session, user: create(:user, :organizer)).token

    [
      [:name, ""],
      [:description, :missing],
      [:venue, ""],
      [:starts_at, 1.minute.ago.iso8601],
      [:starts_at, "not-a-date"],
      [:time_zone, "Hanoi"],
      [:time_zone, "+07:00"],
      [:price_cents, -1],
      [:price_cents, "12.5"],
      [:price_cents, 2**63],
      [:capacity, 0],
      [:capacity, "abc"],
      [:capacity, 2**31],
      [:capacity, :missing],
    ].each do |field, value|
      params = value == :missing ? valid_params.except(field) : valid_params.merge(field => value)
      row = "#{field}: #{value.inspect}"

      assert_no_difference -> { Event.count }, row do
        post_event params, token: token
      end

      assert_response 422, row
      assert_equal({ "error" => "invalid_#{field}" }, response.parsed_body, row)
    end
  end

  test "organizer edits own event and capacity moves tickets_remaining" do
    org = create(:user, :organizer)
    other = create(:user, :organizer)
    event = create(:event, organizer: org, capacity: 10, tickets_remaining: 4)

    patch_event event, { name: "Renamed", price_cents: 2500, capacity: 15, starts_at: "2027-02-01T20:00:00+07:00",
      status: "published", tickets_remaining: 99, organizer_id: other.id, },
      token: create(:session, user: org).token

    assert_response 200
    assert_equal({
      "id" => event.id, "organizer_id" => org.id, "name" => "Renamed", "description" => "Live show",
      "venue" => "Main hall", "starts_at" => "2027-02-01T13:00:00.000000Z", "time_zone" => "UTC",
      "price_cents" => 2500, "capacity" => 15, "tickets_remaining" => 9, "status" => "draft",
    }, response.parsed_body,)
    assert_equal 9, event.reload.tickets_remaining
  end

  test "lowering capacity below tickets sold gets 422 and changes nothing" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, capacity: 10, tickets_remaining: 4)
    token = create(:session, user: org).token

    patch_event event, { name: "Renamed", capacity: 5 }, token: token

    assert_response 422
    assert_equal({ "error" => "invalid_capacity" }, response.parsed_body)
    event.reload
    assert_equal ["Concert", 10, 4], [event.name, event.capacity, event.tickets_remaining]

    patch_event event, { capacity: 6 }, token: token

    assert_response 200
    assert_equal [6, 0], response.parsed_body.values_at("capacity", "tickets_remaining")
  end

  test "another organizer or a buyer gets 404" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org)

    patch_event event, { name: "Mine" }, token: create(:session, user: org).token

    assert_response 200

    [create(:user, :organizer), create(:user)].each do |user|
      patch_event event, { name: "Hijacked" }, token: create(:session, user:).token

      assert_response 404, user.role
      assert_empty response.body, user.role
    end

    assert_equal "Mine", event.reload.name
  end

  test "editing with a missing, unknown or expired token gets 401" do
    expired = create(:session, user: create(:user, :organizer)).token

    assert_no_changes -> { @event.reload.name } do
      [nil, "nope"].each do |token|
        patch_event @event, { name: "Hijacked" }, token: token

        assert_response 401, token.inspect
        assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
      end

      travel 30.days + 1.minute
      patch_event @event, { name: "Hijacked" }, token: expired

      assert_response 401
      assert_equal({ "error" => "unauthorized" }, response.parsed_body)
    end
  end

  test "editing with an invalid field gets 422 invalid_<field> and changes nothing" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org)
    token = create(:session, user: org).token

    [
      [:name, ""],
      [:venue, ""],
      [:starts_at, 1.minute.ago.iso8601],
      [:time_zone, "Hanoi"],
      [:price_cents, -1],
      [:capacity, 0],
      [:capacity, "abc"],
      [:capacity, nil],
      [:capacity, 2**31],
    ].each do |field, value|
      row = "#{field}: #{value.inspect}"

      assert_no_changes -> { event.reload.updated_at }, row do
        patch_event event, { field => value }, token: token
      end

      assert_response 422, row
      assert_equal({ "error" => "invalid_#{field}" }, response.parsed_body, row)
    end
  end

  test "changing price_cents leaves existing orders unchanged" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, price_cents: 1000)
    order = create(:order, event:, status: "paid", amount_cents: 1000)

    assert_no_changes -> { order.reload.updated_at } do
      patch_event event, { price_cents: 2500 }, token: create(:session, user: org).token
    end

    assert_response 200
    assert_equal 2500, response.parsed_body["price_cents"]
    assert_equal 1000, order.reload.amount_cents
  end

  test "event that already started can be edited without touching starts_at" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, starts_at: 1.day.from_now)
    token = create(:session, user: org).token
    travel 2.days

    patch_event event, { name: "Late rename" }, token: token

    assert_response 200
    assert_equal "Late rename", response.parsed_body["name"]
  end

  test "sales report with a missing, unknown or expired token gets 401" do
    expired = create(:session, user: @event.organizer).token

    [nil, "nope"].each do |token|
      get_report token: token

      assert_response 401, token.inspect
      assert_equal({ "error" => "unauthorized" }, response.parsed_body, token.inspect)
    end

    travel 30.days + 1.minute
    get_report token: expired

    assert_response 401
    assert_equal({ "error" => "unauthorized" }, response.parsed_body)
  end

  test "another organizer or a buyer gets 404 on the sales report, even with an unknown time zone" do
    get_report

    assert_response 200

    [create(:user, :organizer), create(:user)].each do |user|
      [{}, { time_zone: "Mars/Olympus_Mons" }].each do |params|
        row = "#{user.role} #{params}"

        get_report token: create(:session, user:).token, **params

        assert_response 404, row
        assert_empty response.body, row
      end
    end
  end

  test "without time_zone the report uses the event's time zone" do
    event = create(:event, time_zone: "Asia/Ho_Chi_Minh")
    create_order(amount_cents: 500, at: Time.utc(2026, 12, 26, 20), event:) # 2026-12-27 03:00 ICT
    create_order(amount_cents: 700, at: Time.utc(2026, 11, 27, 18), event:) # 2026-11-28 01:00 ICT, inside
    create_order(amount_cents: 900, at: Time.utc(2026, 11, 27, 16), event:) # 2026-11-27 23:00 ICT, outside

    get_report event

    assert_response 200
    assert_equal 500, response.parsed_body["2026-12-27"], "Order should land on the event's day"
    assert_equal 0, response.parsed_body["2026-12-26"], "Order shouldn't land on its UTC day"
    assert_equal 700, response.parsed_body["2026-11-28"], "Order after the event-zone window start should count"
    refute response.parsed_body.key?("2026-11-27"), "Days before the event-zone window shouldn't be reported"

    get_report event, time_zone: "UTC"

    assert_equal 500, response.parsed_body["2026-12-26"], "Explicit zone should override the event's"
  end

  test "anyone gets a published event, without organizer_id" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, status: "published", starts_at: Time.utc(2027, 1, 15, 12, 30, 0.123456r),
      time_zone: "Asia/Ho_Chi_Minh", price_cents: 2500, capacity: 100, tickets_remaining: 40,)
    tokens = [nil, "nope", create(:session).token, create(:session, user: create(:user, :organizer)).token,
      create(:session, user: org).token,]

    tokens.each do |token|
      get_event event, token: token

      assert_response 200, token.inspect
      assert_equal({
        "id" => event.id, "name" => "Concert", "description" => "Live show", "venue" => "Main hall",
        "starts_at" => "2027-01-15T12:30:00.123456Z", "time_zone" => "Asia/Ho_Chi_Minh", "price_cents" => 2500,
        "capacity" => 100, "tickets_remaining" => 40, "status" => "published",
      }, response.parsed_body, token.inspect,)
    end
  end

  test "published event that already started is still shown" do
    event = create(:event, status: "published", starts_at: 1.day.from_now)
    travel 2.days

    get_event event

    assert_response 200
    assert_equal event.id, response.parsed_body["id"]
  end

  test "cancelled event is shown to anyone as cancelled" do
    event = create(:event, status: "cancelled")

    get_event event

    assert_response 200
    assert_equal "cancelled", response.parsed_body["status"]
  end

  test "draft is 404 to everyone but its organizer, same as an unknown id" do
    org = create(:user, :organizer)
    draft = create(:event, organizer: org)
    expired = create(:session, user: org).token

    get_event draft, token: create(:session, user: org).token

    assert_response 200
    assert_equal [draft.id, "draft"], response.parsed_body.values_at("id", "status")
    refute response.parsed_body.key?("organizer_id")

    [nil, "nope", create(:session).token, create(:session, user: create(:user, :organizer)).token].each do |token|
      get_event draft, token: token

      assert_response 404, token.inspect
      assert_empty response.body, token.inspect
    end

    get "/events/0"

    assert_response 404
    assert_empty response.body

    travel 30.days + 1.minute
    get_event draft, token: expired

    assert_response 404
    assert_empty response.body
  end

  test "organizer publishes own draft" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org)

    post_status event, :publish, token: create(:session, user: org).token

    assert_response 200
    assert_equal event.reload.as_json, response.parsed_body
    assert_equal "published", response.parsed_body["status"]
  end

  test "repeating publish or cancel answers 200 and changes nothing" do
    org = create(:user, :organizer)
    published = create(:event, organizer: org, status: "published")
    cancelled = create(:event, organizer: org, status: "cancelled")
    token = create(:session, user: org).token

    assert_no_changes -> { published.reload.updated_at } do
      post_status published, :publish, token: token

      assert_response 200
      assert_equal "published", response.parsed_body["status"]
    end

    assert_no_changes -> { cancelled.reload.updated_at } do
      post_status cancelled, :cancel, token: token

      assert_response 200
      assert_equal "cancelled", response.parsed_body["status"]
    end
  end

  test "wrong transition gets 409 invalid_status" do
    org = create(:user, :organizer)
    draft = create(:event, organizer: org)
    cancelled = create(:event, organizer: org, status: "cancelled")
    token = create(:session, user: org).token

    post_status draft, :cancel, token: token

    assert_response 409
    assert_equal({ "error" => "invalid_status" }, response.parsed_body)
    assert_equal "draft", draft.reload.status
    assert_no_enqueued_jobs

    post_status cancelled, :publish, token: token

    assert_response 409
    assert_equal({ "error" => "invalid_status" }, response.parsed_body)
    assert_equal "cancelled", cancelled.reload.status
  end

  test "organizer cancels own published event and enqueues the order job" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, status: "published")
    order = create(:order, event:, status: "paid")

    post_status event, :cancel, token: create(:session, user: org).token

    assert_response 200
    assert_equal "cancelled", response.parsed_body["status"]
    assert_equal "cancelled", event.reload.status
    assert_enqueued_with(job: CancelEventOrdersJob, args: [{ event_id: event.id }])
    assert_equal "paid", order.reload.status
  end

  test "another organizer or a buyer gets 404 on publish and cancel" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org)
    others = [create(:user, :organizer), create(:user)]
    token = create(:session, user: org).token

    others.each do |user|
      post_status event, :publish, token: create(:session, user:).token

      assert_response 404, user.role
      assert_empty response.body, user.role
      assert_equal "draft", event.reload.status, user.role
    end

    post_status event, :publish, token: token

    assert_response 200

    others.each do |user|
      post_status event, :cancel, token: create(:session, user:).token

      assert_response 404, user.role
      assert_empty response.body, user.role
      assert_equal "published", event.reload.status, user.role
      assert_no_enqueued_jobs
    end
  end

  test "publish or cancel with a missing, unknown or expired token gets 401" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, status: "published")
    expired = create(:session, user: org).token

    assert_no_changes -> { event.reload.status } do
      %i[publish cancel].each do |action|
        [nil, "nope"].each do |token|
          post_status event, action, token: token

          assert_response 401, "#{action} #{token.inspect}"
          assert_equal({ "error" => "unauthorized" }, response.parsed_body, "#{action} #{token.inspect}")
        end
      end

      travel 30.days + 1.minute
      %i[publish cancel].each do |action|
        post_status event, action, token: expired

        assert_response 401, action.to_s
        assert_equal({ "error" => "unauthorized" }, response.parsed_body, action.to_s)
      end
    end
  end

  test "cancel job refunds paid orders, cancels pending ones and returns their tickets once" do
    org = create(:user, :organizer)
    event = create(:event, organizer: org, status: "published", capacity: 10, tickets_remaining: 5)
    paid = 2.times.map { create(:order, event:, status: "paid") }
    pending = create(:order, event:, status: "pending")
    refunded = create(:order, event:, status: "refunded")
    other = create(:order, event: @event, status: "paid")
    token = create(:session, user: org).token

    perform_enqueued_jobs { 2.times { post_status event, :cancel, token: token } }

    assert_response 200
    assert_performed_jobs 2
    assert_equal %w[refunded refunded], paid.map { _1.reload.status }
    assert_equal "cancelled", pending.reload.status
    assert_equal "refunded", refunded.reload.status
    assert_equal "paid", other.reload.status
    assert_equal 8, event.reload.tickets_remaining
    assert_equal 10, @event.reload.tickets_remaining
  end

  test "index: guests see only upcoming published events, soonest first, ties by id" do
    later = create(:event, status: "published", starts_at: 2.days.from_now)
    sooner = create(:event, status: "published", starts_at: 1.day.from_now)
    tie_a = create(:event, status: "published", starts_at: 3.days.from_now)
    tie_b = create(:event, status: "published", starts_at: 3.days.from_now)
    create(:event, status: "cancelled", starts_at: 1.day.from_now)
    past = create(:event, status: "published")
    past.update_columns(starts_at: 1.minute.ago)
    now = create(:event, status: "published")
    now.update_columns(starts_at: Time.current)

    get_events

    assert_response 200
    assert_equal [sooner, later, tie_a, tie_b].map(&:id), event_ids
    assert_nil response.parsed_body["next_cursor"]
  end

  test "index: event fields, without organizer_id" do
    event = create(:event, status: "published", name: "Gig", description: "Jazz", venue: "Club",
      starts_at: Time.utc(2027, 1, 15, 12, 30, 0.123456r), time_zone: "Asia/Ho_Chi_Minh", price_cents: 2500,
      capacity: 50, tickets_remaining: 40,)

    get_events

    assert_response 200
    assert_equal({
      "id" => event.id, "name" => "Gig", "description" => "Jazz", "venue" => "Club",
      "starts_at" => "2027-01-15T12:30:00.123456Z", "time_zone" => "Asia/Ho_Chi_Minh", "price_cents" => 2500,
      "capacity" => 50, "tickets_remaining" => 40, "status" => "published",
    }, response.parsed_body["events"].sole,)
  end

  test "index: cursor walks every event once, across ties and microseconds" do
    t = Time.utc(2027, 1, 10)
    events = [t, t + 0.000001r, t + 1.day, t + 1.day, t + 2.days].map do |starts_at|
      create(:event, status: "published", starts_at:)
    end

    collected = []
    requests = 0
    cursor = nil
    loop do
      get_events(per: 1, **{ cursor: }.compact)
      assert_response 200
      collected.concat(event_ids)
      requests += 1
      cursor = response.parsed_body["next_cursor"]
      break if cursor.nil? || requests > 10
    end

    assert_equal events.map(&:id), collected
    assert_equal 5, requests, "The last full page shouldn't carry a cursor"
  end

  test "index: per defaults to 10 and is capped at 100" do
    org = create(:user, :organizer)
    now = Time.current
    Event.insert_all(101.times.map do |i|
      { organizer_id: org.id, name: "E#{i}", description: "d", venue: "v", starts_at: now + (i + 1).hours,
        time_zone: "UTC", price_cents: 0, capacity: 1, tickets_remaining: 1, status: "published", }
    end)

    get_events

    assert_response 200
    assert_equal 10, event_ids.size

    get_events per: 1000

    assert_equal 100, event_ids.size
  end

  test "index: bad per gets 400 invalid_per_page" do
    ["abc", "0", "-1", "2.5"].each do |value|
      get_events per: value

      assert_response 400, value
      assert_equal({ "error" => "invalid_per_page" }, response.parsed_body, value)
    end
  end

  test "index: tampered or orders cursor gets 400 invalid_cursor" do
    2.times { create(:event, status: "published") }

    get_events per: 1

    assert_response 200

    [
      response.parsed_body["next_cursor"] + "x",
      Rails.application.message_verifier(:orders_cursor).generate(["1", Time.current.utc.iso8601(6), 1]),
    ].each do |cursor|
      get_events per: 1, cursor: cursor

      assert_response 400
      assert_equal({ "error" => "invalid_cursor" }, response.parsed_body)
    end
  end

  test "index: a page is one query" do
    3.times { create(:event, status: "published") }

    assert_queries_count(1) { get_events per: 2 }

    assert_response 200
    assert_equal 2, event_ids.size
  end

  test "index: a cursor in the pre-refactor format still pages" do
    first = create(:event, status: "published", starts_at: 1.day.from_now)
    second = create(:event, status: "published", starts_at: 2.days.from_now)
    cursor = Rails.application.message_verifier(:events_cursor)
      .generate([first.reload.starts_at.utc.iso8601(6), first.id])

    get_events(per: 1, cursor:)

    assert_response 200
    assert_equal [second.id], event_ids
    assert_nil response.parsed_body["next_cursor"]
  end

  test "index: bad per wins over bad cursor" do
    get_events per: "0", cursor: "nope"

    assert_response 400
    assert_equal({ "error" => "invalid_per_page" }, response.parsed_body)
  end

  test "summary create returns 202 with a pending request and enqueues the job" do
    create_order amount_cents: 500, at: 2.days.ago
    create_order amount_cents: 700, at: 2.days.ago
    create_order amount_cents: 300, at: Time.current

    post_summary

    assert_response 202
    id = response.parsed_body["id"]
    assert_equal({ "id" => id, "status" => "pending" }, response.parsed_body)
    request = AiRequest.find(id)
    assert_equal [@event.organizer, @event, "sales_summary"], [request.user, request.event, request.kind]
    assert_equal [1500, "2026-12-26", 30], request.input.values_at("total_cents", "best_day", "since")
    assert_enqueued_with(job: SummarizeSalesJob, args: [{ ai_request_id: id }])
  end

  test "summary honours since and time_zone" do
    event = create(:event, time_zone: "Asia/Ho_Chi_Minh")

    post_summary event, since: 7

    assert_response 202
    input = AiRequest.find(response.parsed_body["id"]).input
    assert_equal 8, input["daily_revenue"].size
    assert_equal "Asia/Ho_Chi_Minh", input["time_zone"]

    post_summary event, since: 7, time_zone: "UTC"

    assert_response 202
    assert_equal "Etc/UTC", AiRequest.find(response.parsed_body["id"]).input["time_zone"]
  end

  test "a done summary with the same input is returned without a new row, job or LLM call" do
    create_order amount_cents: 1500, at: 2.days.ago
    token = create(:session, user: @event.organizer).token
    stub_replies({ summary: "Sales reached 1500 cents.", best_day: "2026-12-26", total_cents: 1500 }.to_json,
      cost: 0.001,)

    post_summary token: token

    assert_response 202
    id = response.parsed_body["id"]
    perform_enqueued_jobs

    assert_no_difference -> { AiRequest.count } do
      assert_no_enqueued_jobs { post_summary token: token }
    end

    assert_response 202
    assert_equal({ "id" => id, "status" => "done" }, response.parsed_body)
    assert_llm_requests 1

    post_summary token: token, time_zone: "Asia/Ho_Chi_Minh"

    assert_response 202
    assert_not_equal id, response.parsed_body["id"]
    assert_equal "pending", response.parsed_body["status"]

    create_order amount_cents: 100, at: Time.current
    post_summary token: token

    assert_response 202
    assert_not_equal id, response.parsed_body["id"]
    assert_equal "pending", response.parsed_body["status"]
  end

  test "summary 404 for another organizer, a buyer or an unknown id, even with a bad time_zone or since" do
    owner = create(:session, user: @event.organizer).token

    post_summary token: owner

    assert_response 202

    bad = [{}, { time_zone: "Mars/Olympus_Mons" }, { since: "abc" }]
    [create(:user, :organizer), create(:user)].each do |user|
      token = create(:session, user:).token
      bad.each do |params|
        row = "#{user.role} #{params}"

        post_summary token: token, **params

        assert_response 404, row
        assert_empty response.body, row
      end
    end

    bad.each do |params|
      post_summary Event.new(id: 0), token: owner, **params

      assert_response 404, params.inspect
      assert_empty response.body, params.inspect
    end
  end

  test "an array time_zone is 400 on the report and the summary" do
    token = create(:session, user: @event.organizer).token
    headers = { "Authorization" => "Bearer #{token}" }
    post_summary token: token

    assert_response 202

    get("/events/#{@event.id}/sales_report?time_zone[]=x", headers:)

    assert_response 400

    post("/events/#{@event.id}/sales_report/summary?time_zone[]=x", headers:)

    assert_response 400
  end

  test "summary 400 for an unknown time_zone, and invalid_since for a bad since" do
    token = create(:session, user: @event.organizer).token

    [90, 1].each do |since|
      post_summary token: token, since: since

      assert_response 202, since.to_s
    end

    post_summary token: token, time_zone: "Mars/Olympus_Mons"

    assert_response 400
    assert_empty response.body

    %w[0 91 abc 1.5 0x1f].each do |since|
      ApplicationController.cache_store.clear

      post_summary token: token, since: since

      assert_response 400, since
      assert_equal({ "error" => "invalid_since" }, response.parsed_body, since)
    end
  end

  test "summary without a token gets 401" do
    post_summary

    assert_response 202

    post_summary token: nil

    assert_response 401
    assert_equal({ "error" => "unauthorized" }, response.parsed_body)
  end

  test "the 6th summary in a minute gets 429, per user" do
    token = create(:session, user: @event.organizer).token
    other = create(:event)

    5.times do
      post_summary token: token

      assert_response 202
    end

    post_summary token: token

    assert_response 429
    assert_equal({ "error" => "rate_limited" }, response.parsed_body)

    post_summary other

    assert_response 202

    travel 61.seconds
    post_summary token: token

    assert_response 202
  end

  private

  def valid_params
    { name: "Gig", description: "Live show", venue: "Main hall", starts_at: 1.month.from_now.iso8601,
      time_zone: "UTC", price_cents: 1000, capacity: 10, }
  end

  def post_event(params, token: nil)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    post "/events", params:, headers:, as: :json
  end

  def patch_event(event, params, token: nil)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    patch "/events/#{event.id}", params:, headers:, as: :json
  end

  def get_report(event = @event, token: create(:session, user: event.organizer).token, **params)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    get "/events/#{event.id}/sales_report", params:, headers:
  end

  def post_summary(event = @event, token: create(:session, user: event.organizer).token, **params)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    post "/events/#{event.id}/sales_report/summary?#{params.to_query}", headers:
  end

  def get_event(event, token: nil)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    get "/events/#{event.id}", headers:
  end

  def get_events(**params) = get("/events", params:)

  def event_ids = response.parsed_body["events"].map { _1["id"] }


  def create_order(amount_cents:, at:, status: "paid", event: @event, user_id: 1)
    create(:order, event:, user_id:, status:, amount_cents:, created_at: at)
  end

  def post_status(event, action, token: nil)
    headers = token ? { "Authorization" => "Bearer #{token}" } : {}
    post "/events/#{event.id}/#{action}", headers:, as: :json
  end
end
