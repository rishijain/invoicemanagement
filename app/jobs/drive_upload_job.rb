class DriveUploadJob < ApplicationJob
  queue_as :default
  retry_on StandardError, wait: 5.seconds, attempts: 3

  def perform(invoice_id)
    invoice = Invoice.find(invoice_id)

    # Already in the sheet, nothing left to do (idempotent)
    return if invoice.sheet_update_completed?

    # Only continue to the sheet for an invoice that was read successfully
    unless invoice.parsing_completed?
      Rails.logger.warn "⚠️ Parsing not complete for invoice ##{invoice.id}, skipping Drive upload"
      return
    end

    # The image is normally in Drive already, from when it was received
    upload(invoice) unless invoice.drive_upload_completed?

    # Enqueue next job in the chain
    SheetUpdateJob.perform_later(invoice.id)
  end

  private

  def upload(invoice)
    invoice.update!(drive_upload_status: "processing")
    DriveUploader.new(invoice).upload
  rescue StandardError => e
    invoice.mark_step_failed!("drive_upload", e.message)
    raise # Re-raise to trigger retry
  end
end
