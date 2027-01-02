require "test_helper"

class AnswerOrderQuestionJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    travel_to Time.utc(2026, 12, 28, 12)
    @user = create(:user)
    @ai_request = create(:ai_request, :order_question, user: @user)
  end

  test "get_order runs the tool and saves the answer, the order ids and the usage" do
    order = create(:order, user_id: @user.id, status: "paid")
    stub_replies tool_call(:get_order, order_id: order.id), "Your order is paid.", cost: 0.001

    perform

    assert_equal "done", @ai_request.status
    assert_equal({ "answer" => "Your order is paid.", "order_ids" => [order.id] }, @ai_request.output)
    assert_equal [2, 2, 4000], [@ai_request.input_tokens, @ai_request.output_tokens, @ai_request.cost_microusd]
    assert_llm_requests 2
    assert_includes tool_messages.last, '"status":"paid"'
    assert_equal order.id, JSON.parse(tool_messages.last)["id"]
  end

  test "get_order on another user's, an unknown or a malformed id returns not found" do
    others = create(:order, user_id: create(:user).id)
    own = create(:order, user_id: @user.id)

    [others.id, 0, "abc", [own.id]].each do |id|
      @ai_request = create(:ai_request, :order_question, user: @user)
      stub_replies tool_call(:get_order, order_id: id), "ok"

      perform

      assert_equal({ "error" => "not found" }, JSON.parse(tool_messages.last), id.inspect)
      assert_equal ["done", []], [@ai_request.status, @ai_request.output["order_ids"]], id.inspect
    end
  end

  test "get_order accepts a decimal string id but not a float or radix string" do
    own = create(:order, user_id: @user.id)

    { own.id + 0.5 => nil, "0x#{own.id.to_s(16)}" => nil, own.id.to_s => own.id }.each do |id, found|
      @ai_request = create(:ai_request, :order_question, user: @user)
      stub_replies tool_call(:get_order, order_id: id), "ok"

      perform

      result = JSON.parse(tool_messages.last)
      if found
        assert_equal found, result["id"], id.inspect
      else
        assert_equal({ "error" => "not found" }, result, id.inspect)
      end
    end
  end

  test "list_orders returns this user's newest orders, at most 10, with status and limit" do
    orders = Array.new(12) do |i|
      create(:order, user_id: @user.id, status: i.in?([1, 3]) ? "paid" : "pending", created_at: (12 - i).minutes.ago)
    end
    create_list(:order, 2, user_id: create(:user).id, status: "paid")
    newest = orders.reverse.first(10).map(&:id)
    paid = [orders[3].id, orders[1].id]

    {
      {} => newest,
      { status: "paid", limit: 2 } => paid,
      { limit: 50 } => newest,
      { limit: 0 } => newest.first(1),
    }.each do |arguments, ids|
      @ai_request = create(:ai_request, :order_question, user: @user)
      stub_replies tool_call(:list_orders, **arguments), "ok"

      perform

      assert_equal ids, listed_ids(tool_messages.last), arguments.inspect
      assert_equal ids, @ai_request.output["order_ids"], arguments.inspect
    end

    @ai_request = create(:ai_request, :order_question, user: @user)
    stub_replies tool_call(:list_orders, status: "paid", limit: 2), tool_call(:list_orders), "ok"

    perform

    assert_equal paid | newest, @ai_request.output["order_ids"]
  end

  test "an unknown status is a tool error and the loop goes on" do
    create(:order, user_id: @user.id)
    stub_replies tool_call(:list_orders, status: "shipped"), "ok"

    perform

    assert_includes tool_messages.last, "unknown status"
    assert_equal ["done", []], [@ai_request.status, @ai_request.output["order_ids"]]
  end

  test "get_event shows what GET /events/:id shows, else not found" do
    @user = create(:user, :organizer)
    published = create(:event, :published)
    others_draft = create(:event)
    own_draft = create(:event, organizer: @user)
    seen = ->(event) { { "id" => event.id, "name" => event.name, "tickets_remaining" => event.tickets_remaining } }

    {
      published => seen.(published),
      others_draft => { "error" => "not found" },
      own_draft => seen.(own_draft),
    }.each do |event, result|
      @ai_request = create(:ai_request, :order_question, user: @user)
      stub_replies tool_call(:get_event, event_id: event.id), "ok"

      perform

      assert_equal result, JSON.parse(tool_messages.last)
    end
  end

  test "a missing or unknown tool argument is sent back to the model, and the loop goes on" do
    other = create(:user)
    stub_replies tool_call(:get_order), tool_call(:list_orders, user_id: other.id), "ok"

    perform

    assert_includes tool_messages.first, "missing keyword: order_id"
    assert_includes tool_messages.last, "unknown keyword: user_id"
    assert_equal "done", @ai_request.status
  end

  test "the round limit fails the request as llm_error and keeps the spend" do
    stub_replies tool_call(:list_orders), cost: 0.001

    perform

    assert_equal ["failed", "llm_error", 8000], [@ai_request.status, @ai_request.error, @ai_request.cost_microusd]
    assert_llm_requests 4
    assert_no_enqueued_jobs
  end

  test "the cost limit fails the request as llm_error" do
    stub_replies tool_call(:list_orders), cost: 0.01

    perform

    assert_equal ["failed", "llm_error"], [@ai_request.status, @ai_request.error]
    assert_llm_requests 1
  end

  test "asks deepseek-flash with thinking off, the three tools, and the question as the user message" do
    stub_replies "ok"

    perform

    assert_llm_requested :chat, model: "deepseek-flash", thinking: ->(t) { t&.disabled? }
    assert_equal %w[get_event get_order list_orders], llm_requests.last.options[:tools].keys.map(&:to_s).sort
    messages = llm_requests.last.input
    assert_equal [:user, "Where is my order?"], [messages.last.role, messages.last.content]
    messages[...-1].each { refute_includes _1.content.to_s, "Where is my order?" }
  end

  test "budget: a blocked request fails as budget_exceeded with no LLM call" do
    create(:ai_request, cost_microusd: 1_000_000)

    perform

    assert_equal ["failed", "budget_exceeded"], [@ai_request.status, @ai_request.error]
    assert_no_llm_requests
  end

  private

  def perform
    AnswerOrderQuestionJob.perform_now(ai_request_id: @ai_request.id)
    @ai_request.reload
  end

  def tool_messages
    llm_requests.last.input.select { _1.role == :tool }.map(&:content)
  end

  def listed_ids(message)
    JSON.parse(message)["orders"].map { _1["id"] }
  end
end
