class SignUp
  class EmailTaken < StandardError
  end

  class << self
    def call(email: nil, password: nil, role: nil, ip_address:, user_agent:)
      User.transaction do
        user = User.create!(email:, password:, role:)
        session = user.sessions.create!(ip_address:, user_agent:)
        [ user, session.token ]
      end
    rescue ActiveRecord::RecordNotUnique
      raise EmailTaken
    end
  end
end
