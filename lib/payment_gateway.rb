module PaymentGateway
  class Declined < StandardError
  end

  class Unavailable < StandardError
  end

  class << self
    # ponytail: Fake is the only gateway; read config here when a real one lands
    def client = Fake
  end
end
