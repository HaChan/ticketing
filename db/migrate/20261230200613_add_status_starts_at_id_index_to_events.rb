class AddStatusStartsAtIdIndexToEvents < ActiveRecord::Migration[8.1]
  def change
    add_index :events, %i[status starts_at id]
  end
end
