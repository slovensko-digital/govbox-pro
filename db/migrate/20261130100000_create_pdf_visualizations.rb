class CreatePdfVisualizations < ActiveRecord::Migration[8.1]
  def change
    create_table :pdf_visualizations do |t|
      t.references :owner, polymorphic: true, null: false, index: { unique: true }
      t.integer :status, null: false
      t.string :content_digest, null: false
      t.binary :content
      t.timestamps
    end
  end
end
