namespace :payments do
  desc "Refund orphaned payments: charges whose order was no longer payable"
  task refund_orphans: :environment do
    puts "Refunded #{RefundOrphanedPayments.()} orphaned payments"
  end
end
