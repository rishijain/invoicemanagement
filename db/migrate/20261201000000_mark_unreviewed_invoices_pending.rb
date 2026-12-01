class MarkUnreviewedInvoicesPending < ActiveRecord::Migration[8.1]
  # Invoices awaiting review used to be saved as "processing". Saving the review
  # form removes "parsed_at" from extracted_data, so rows that still have it were never saved.
  def up
    execute <<~SQL
      UPDATE invoices SET status = 'pending'
      WHERE status = 'processing' AND parsing_status = 'completed'
        AND drive_upload_status = 'pending' AND jsonb_exists(extracted_data, 'parsed_at')
    SQL
  end

  def down
  end
end
