class ExpireOrdersJob < ApplicationJob
  retry_on ActiveRecord::Deadlocked, ActiveRecord::ConnectionNotEstablished,
    wait: :polynomially_longer, attempts: 5

  def perform
    logger.info "ExpireOrdersJob expired=#{Order.expire_due}"
  end
end
