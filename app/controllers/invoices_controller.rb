class InvoicesController < ApplicationController
  def index
    invoices = Invoice.with_attached_image.order(created_at: :desc).to_a
    @counts = invoices.map(&:progress).tally
    @total = invoices.size
    @filter = params[:progress].presence_in(Invoice::PROGRESS_LABELS.keys.map(&:to_s))&.to_sym
    @invoices = @filter ? invoices.select { |invoice| invoice.progress == @filter } : invoices
  end

  def new
    @invoice = Invoice.new
  end

  # Saves every image, then pushes one Drive upload job per invoice.
  # Each job goes on to read its invoice, so nothing is read before it is in Drive.
  def create
    files = Array(params[:images]).select { |file| file.respond_to?(:original_filename) }

    if files.empty?
      redirect_to new_invoice_path, alert: "Please choose at least one image."
      return
    end

    invoices = files.map { |file| Invoice.create(image: file, status: "pending") }
    saved, rejected = invoices.partition(&:persisted?)
    saved.each { |invoice| DriveUploadJob.perform_later(invoice.id) }

    notice = "#{helpers.pluralize(saved.size, 'invoice')} uploaded. They are being saved to Google Drive and read now."
    alert = "#{helpers.pluralize(rejected.size, 'file')} could not be saved." if rejected.any?
    redirect_to review_invoices_path, notice: notice, alert: alert
  end

  # Everything that still needs the user's attention before it goes to the sheet
  def review
    @invoices = Invoice.awaiting_review.with_attached_image.order(:id)
    others = Invoice.where.not(id: @invoices.map(&:id)).where.not(status: "completed").to_a.group_by(&:progress)
    @preparing = Invoice::PREPARING.sum { |key| others.fetch(key, []).size }
    @failed = others.values_at(*Invoice::FAILED_BEFORE_REVIEW).flatten.compact
  end

  def show
    @invoice = Invoice.find(params[:id])
  end

  # Approve & upload: the image is already in Drive, so this sends the row to the sheet
  def update
    @invoice = Invoice.find(params[:id])

    unless @invoice.parsing_completed? && @invoice.status_pending?
      redirect_to after_update_path, alert: "Invoice ##{@invoice.id} is not waiting for review."
      return
    end

    if @invoice.update(invoice_update_params)
      @invoice.update!(status: "processing")

      if @invoice.drive_upload_completed?
        SheetUpdateJob.perform_later(@invoice.id)
      else
        # Read before the image reached Drive (earlier version of the app)
        DriveUploadJob.perform_later(@invoice.id)
      end

      redirect_to after_update_path, notice: "Invoice ##{@invoice.id} approved and queued for the Google Sheet."
    else
      render :show, status: :unprocessable_entity
    end
  end

  # Runs the failed step again
  def retry
    invoice = Invoice.find(params[:id])

    case invoice.progress
    when :drive_failed
      invoice.update!(drive_upload_status: "pending", status: "pending", error_message: nil)
      DriveUploadJob.perform_later(invoice.id)
    when :reading_failed
      invoice.update!(parsing_status: "pending", status: "pending", error_message: nil)
      InvoiceParseJob.perform_later(invoice.id)
    when :sheet_failed
      invoice.update!(sheet_update_status: "pending", status: "processing", error_message: nil)
      SheetUpdateJob.perform_later(invoice.id)
    else
      redirect_to review_invoices_path, alert: "Invoice ##{invoice.id} has nothing to retry."
      return
    end

    redirect_to params[:from] == "index" ? invoices_path : review_invoices_path, notice: "Invoice ##{invoice.id} queued to try again."
  end

  def thank_you
  end

  private

  def after_update_path
    case params[:from]
    when "review" then review_invoices_path
    when "needs_review" then invoices_path(progress: "needs_review")
    else invoice_path(@invoice)
    end
  end

  def invoice_update_params
    permitted = params.require(:invoice).permit(
      extracted_data: [
        :date,
        :particulars,
        :classification,
        :description,
        :amount_inr,
        :amount_usd,
        :mode_of_transaction
      ]
    )
    # Type isn't editable: every invoice is saved as a debit
    permitted[:extracted_data] = permitted[:extracted_data].to_h.merge("type" => "debit")
    permitted
  end
end
