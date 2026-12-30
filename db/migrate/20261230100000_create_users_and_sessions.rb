class CreateUsersAndSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :email, null: false
      t.string :password_digest, null: false
      t.string :role, null: false
      t.string :time_zone, null: false, default: "UTC"
      t.timestamps
      t.index :email, unique: true
      t.check_constraint "email = lower(email)", name: "users_email_lowercase"
      t.check_constraint "role IN ('buyer', 'organizer')", name: "users_role_check"
    end

    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token_digest, null: false, index: { unique: true }
      t.string :ip_address
      t.string :user_agent
      t.timestamps
    end
  end
end
