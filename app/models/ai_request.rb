class AiRequest < ApplicationRecord
  belongs_to :user
  belongs_to :event, optional: true
  enum :kind, { sales_summary: "sales_summary", order_question: "order_question" }, validate: true
  enum :status, { pending: "pending", done: "done", failed: "failed" }, validate: true
end
