class AddOrganizerCreatedIdDescIndexToEvents < ActiveRecord::Migration[8.1]
  def change
    add_index :events, %i[organizer_id created_at id], name: "events_organizer_created_id_desc",
      order: { created_at: :desc, id: :desc }
  end
end
