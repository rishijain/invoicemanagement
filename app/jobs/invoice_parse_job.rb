class InvoiceParseJob < ApplicationJob
  queue_as :default
  retry_on StandardError, wait: 5.seconds, attempts: 3

  # Reads the invoice with Claude. Runs after the image is safely in Google Drive.
  def perform(invoice_id)
    invoice = Invoice.find(invoice_id)

    # Skip if already completed (idempotent)
    return if invoice.parsing_completed?

    invoice.update!(parsing_status: "processing")

    invoice.mark_parsing_complete!(InvoiceParser.new(invoice).parse)
  rescue StandardError => e
    invoice&.mark_step_failed!("parsing", e.message)
    raise # Re-raise to trigger retry
  end
end
