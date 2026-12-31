module PaymentGateway
  class Fake
    class << self
      def charge(token:, **)
        case token
        when "tok_ok" then "fake_#{SecureRandom.hex(12)}"
        when "tok_error" then raise Unavailable
        else raise Declined
        end
      end

      def refund(_payment_ref) = nil
    end
  end
end
