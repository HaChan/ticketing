require "test_helper"
require "minitest/mock"

class OrdersControllerTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  setup do
    @event = Event.create!(name: "Concert", tickets_remaining: 10)
  end

  teardown do
    OrderKey.delete_all
    Order.delete_all
    Event.delete_all
  end

  test "new key, purchase succeeds" do
    assert_difference -> { Order.count } => 1, -> { @event.reload.tickets_remaining } => -1 do
      post_order key: new_key, event_id: @event.id, user_id: 1
    end

    assert_response 201
    assert_equal({ "id" => Order.last.id, "event_id" => @event.id, "user_id" => 1 },
      response.parsed_body.slice("id", "event_id", "user_id"))
  end

  test "new key, event sold out" do
    @event.update!(tickets_remaining: 0)

    assert_no_difference -> { Order.count } do
      post_order key: new_key, event_id: @event.id
    end

    assert_response 409
    assert_equal({ "error" => "sold_out" }, response.parsed_body)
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
    other_event = Event.create!(name: "Play", tickets_remaining: 10)
    post_order key:, event_id: @event.id
    assert_response 201

    assert_no_difference [-> { Order.count }, -> { other_event.reload.tickets_remaining }] do
      post_order key:, event_id: other_event.id
    end

    assert_response 422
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

  private

  def new_key = SecureRandom.uuid

  def post_order(key:, event_id:, user_id: 1, session: self)
    headers = key ? { "Idempotency-Key" => key } : {}
    session.post "/orders", params: { event_id:, user_id: }, headers:, as: :json
    [session.response.status, session.response.body.presence && session.response.parsed_body]
  end
end
