class Event < ApplicationRecord
  enum :status, { draft: "draft", published: "published", cancelled: "cancelled" }, validate: true

  belongs_to :organizer, class_name: "User"
  has_many :orders

  scope :visible_to, ->(user) { not_draft.or(where(organizer: user)) }

  validates :name, :description, :venue, :starts_at, presence: true
  validates :starts_at, comparison: { greater_than: -> { Time.current }, allow_nil: true }, if: :starts_at_changed?
  validates :time_zone, inclusion: { in: TZInfo::Timezone.all_identifiers }
  # upper bounds are the column limits: past them the insert raises instead of answering 422
  validates :price_cents, numericality: { only_integer: true, in: 0..(2**63 - 1) }
  validates :capacity, numericality: { only_integer: true, in: 1..(2**31 - 1) }

  class << self
    def upcoming_page(cursor: nil, per: 10)
      relation = published.where("starts_at > ?", Time.current).order(:starts_at, :id).limit(per)
      cursor.present? ? relation.where("(starts_at, id) > (?, ?)", *cursor) : relation
    end

    # Paid orders only (FR-ORD-7). 'paid' is a literal so the partial index orders_paid_event_created_cov applies.
    # ponytail: quantity is not in that index's INCLUDE, so each paid order is read from the table;
    # add it there if /organizer/events gets slow.
    def with_sales
      select("events.*, sales.tickets_sold, sales.revenue_cents").joins(<<~SQL.squish)
        CROSS JOIN LATERAL (SELECT COALESCE(SUM(quantity), 0) AS tickets_sold, COALESCE(SUM(amount_cents), 0)::bigint AS revenue_cents
          FROM orders WHERE orders.event_id = events.id AND orders.status = 'paid') sales
      SQL
    end

    def page_newest_first(cursor: nil, per: 10)
      relation = order(created_at: :desc, id: :desc).limit(per)
      cursor.present? ? relation.where("(events.created_at, events.id) < (?, ?)", *cursor) : relation
    end
  end

  def update_details(attributes)
    assign_attributes(attributes)
    return false if invalid?

    transaction do
      if capacity_changed? && !shift_capacity
        errors.add(:capacity, "is below tickets sold")
        return false
      end
      save!
    end
    reload
    true
  end

  def publish!
    Event.where(id:, status: :draft).update_all(status: :published, updated_at: Time.current)
    reload.published?
  end

  def cancel!
    transaction do
      changed = Event.where(id:, status: :published).update_all(status: :cancelled, updated_at: Time.current) == 1
      # Decide refunds at cancel time: the job may run after the event starts.
      orders.start_refunds if changed && starts_at.future?
    end
    reload.cancelled?
  end

  def as_json(options = nil)
    super({ only: %i[id organizer_id name description venue time_zone price_cents capacity tickets_remaining status] }
      .merge(options || {})).merge("starts_at" => starts_at.utc.iso8601(6))
  end

  def as_public_json = as_json.except("organizer_id")

  private

  def shift_capacity
    Event.where(id:).where("capacity - tickets_remaining <= ?", capacity)
      .update_all(["tickets_remaining = tickets_remaining + :cap - capacity, capacity = :cap", { cap: capacity }]) == 1
  end
end
