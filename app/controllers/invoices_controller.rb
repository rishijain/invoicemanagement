class InvoicesController < ApplicationController
  # Keeps a slow or hanging Drive call from holding up reading the invoice
  DRIVE_UPLOAD_TIMEOUT = 30 # seconds

  def index
    invoices = Invoice.order(created_at: :desc).to_a
    @counts = invoices.map(&:progress).tally
    @total = invoices.size
    @filter = params[:progress].presence_in(Invoice::PROGRESS_LABELS.keys.map(&:to_s))&.to_sym
    @invoices = @filter ? invoices.select { |invoice| invoice.progress == @filter } : invoices
  end

  def new
    @invoice = Invoice.new
  end

  def create
    @invoice = Invoice.new(invoice_params)
    @invoice.status = "pending" # becomes "processing" once the user clicks Save & Upload

    if @invoice.save
      # The image goes to Drive first, so it is kept even if reading fails
      drive_uploaded = upload_to_drive(@invoice)

      begin
        # Parse invoice immediately (synchronous)
        parser = InvoiceParser.new(@invoice)
        extracted_data = parser.parse

        # Save extracted data
        @invoice.update!(
          extracted_data: extracted_data,
          parsing_status: "completed"
        )

        notice = "Invoice uploaded and processed successfully! Please review the extracted data."
        notice += " The Google Drive upload failed and will be retried when you save." unless drive_uploaded

        redirect_to invoice_path(@invoice), notice: notice
      rescue StandardError => e
        @invoice.update(
          parsing_status: "failed",
          error_message: e.message
        )
        redirect_to new_invoice_path, alert: "Failed to process invoice: #{e.message}"
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @invoice = Invoice.find(params[:id])
  end

  def update
    @invoice = Invoice.find(params[:id])

    if @invoice.update(invoice_update_params)
      # Mark as ready for upload and enqueue background jobs
      @invoice.update!(status: "processing")

      # Enqueue Drive upload (which will then enqueue Sheet update)
      DriveUploadJob.perform_later(@invoice.id)

      redirect_to invoice_path(@invoice), notice: "Invoice saved and queued for upload to Google Drive and Sheets!"
    else
      render :show, status: :unprocessable_entity
    end
  end

  def thank_you
  end

  private

  # A failure here is not fatal: the drive status stays pending and DriveUploadJob uploads after save
  def upload_to_drive(invoice)
    DriveUploader.new(invoice).upload(timeout: DRIVE_UPLOAD_TIMEOUT)
    true
  rescue StandardError => e
    Rails.logger.warn "⚠️ Drive upload failed for invoice ##{invoice.id}: #{e.class}: #{e.message}"
    false
  end

  def invoice_params
    params.require(:invoice).permit(:image)
  end

  def invoice_update_params
    params.require(:invoice).permit(
      extracted_data: [
        :date,
        :particulars,
        :type,
        :classification,
        :description,
        :amount_inr,
        :amount_usd,
        :mode_of_transaction
      ]
    )
  end
end
