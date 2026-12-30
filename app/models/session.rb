class Session < ApplicationRecord
  belongs_to :user

  attr_reader :token

  before_create do
    @token = SecureRandom.urlsafe_base64(32)
    self.token_digest = Digest::SHA256.hexdigest(@token)
  end
end
