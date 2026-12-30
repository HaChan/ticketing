class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :events, foreign_key: :organizer_id, inverse_of: :organizer

  normalizes :email, with: -> { _1.strip.downcase }

  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :password, length: { minimum: 12 }, allow_nil: true
  validates :role, inclusion: { in: %w[buyer organizer] }

  def organizer? = role == "organizer"

  def as_json(options = nil) = super({ only: %i[id email role time_zone] }.merge(options || {}))
end
