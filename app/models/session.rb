class Session < ApplicationRecord
  belongs_to :user

  attr_reader :token

  before_create do
    @token = SecureRandom.urlsafe_base64(32)
    self.token_digest = Digest::SHA256.hexdigest(@token)
  end

  class << self
    def authenticate(token) = where(created_at: 30.days.ago..).find_by(token_digest: Digest::SHA256.hexdigest(token))
  end
end
