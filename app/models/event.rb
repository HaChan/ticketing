class Event < ApplicationRecord
  STATUSES = %w[draft published cancelled].freeze

  belongs_to :organizer, class_name: "User"
  has_many :orders

  validates :name, :description, :venue, :starts_at, presence: true
  validates :starts_at, comparison: { greater_than: -> { Time.current }, allow_nil: true }, if: :starts_at_changed?
  validates :time_zone, inclusion: { in: TZInfo::Timezone.all_identifiers }
  # upper bounds are the column limits: past them the insert raises instead of answering 422
  validates :price_cents, numericality: { only_integer: true, in: 0..(2**63 - 1) }
  validates :capacity, numericality: { only_integer: true, in: 1..(2**31 - 1) }
  validates :status, inclusion: { in: STATUSES }

  def as_json(options = nil)
    super({ only: %i[id organizer_id name description venue time_zone price_cents capacity tickets_remaining status] }
      .merge(options || {})).merge("starts_at" => starts_at.utc.iso8601(6))
  end
end
