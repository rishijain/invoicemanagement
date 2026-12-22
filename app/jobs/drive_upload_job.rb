require "google/apis/drive_v3"
require "googleauth"
require "googleauth/stores/file_token_store"

class DriveUploadJob < ApplicationJob
  queue_as :default
  retry_on StandardError, wait: 5.seconds, attempts: 3

  def perform(invoice_id)
    invoice = Invoice.find(invoice_id)

    # Skip if already completed (idempotent)
    return if invoice.drive_upload_completed?

    # Update status to processing
    invoice.update!(drive_upload_status: "processing")

    # Upload to Google Drive
    drive_url, file_id = upload_to_google_drive(invoice)

    # Mark upload complete and save URL/file_id
    invoice.mark_drive_upload_complete!(drive_url, file_id)

    # Next in the chain: read the invoice. (An invoice that was already read and
    # approved before its upload, from an earlier version of the app, goes to the sheet.)
    if !invoice.parsing_completed?
      InvoiceParseJob.perform_later(invoice.id)
    elsif !invoice.status_pending?
      SheetUpdateJob.perform_later(invoice.id)
    end

  rescue StandardError => e
    invoice.mark_step_failed!("drive_upload", e.message)
    raise # Re-raise to trigger retry
  end

  private

  def upload_to_google_drive(invoice)
    Rails.logger.info "☁️ Uploading image to Google Drive for invoice ##{invoice.id}"

    # Initialize Google Drive service
    service = Google::Apis::DriveV3::DriveService.new
    service.authorization = get_google_credentials

    # Prepare file metadata
    folder_id = ENV.fetch("GOOGLE_DRIVE_FOLDER_ID")

    # The invoice hasn't been read yet, so the name comes from the uploaded file
    filename = "Invoice #{invoice.id} - #{invoice.image.filename}"

    file_metadata = {
      name: filename,
      parents: [ folder_id ]
    }

    # Upload the file
    invoice.image.open do |file|
      uploaded_file = service.create_file(
        file_metadata,
        fields: "id, webViewLink, webContentLink",
        upload_source: file.path,
        content_type: invoice.image.content_type
      )

      file_id = uploaded_file.id
      # Use webViewLink for private access (requires Google account)
      drive_url = uploaded_file.web_view_link

      Rails.logger.info "✅ Uploaded to Google Drive: #{filename}"

      [ drive_url, file_id ]
    end
  end

  def get_google_credentials
    client_id = ENV.fetch("GOOGLE_OAUTH_CLIENT_ID")
    client_secret = ENV.fetch("GOOGLE_OAUTH_CLIENT_SECRET")
    refresh_token = ENV["GOOGLE_OAUTH_REFRESH_TOKEN"].presence

    if refresh_token.nil?
      raise "No Google OAuth refresh token found. Run: bin/rails google:authorize"
    end

    # Create credentials directly from refresh token (no token file needed)
    credentials = Google::Auth::UserRefreshCredentials.new(
      client_id: client_id,
      client_secret: client_secret,
      scope: [ "https://www.googleapis.com/auth/drive.file" ],
      refresh_token: refresh_token
    )

    # Fetch access token (will use refresh token automatically)
    credentials.fetch_access_token!

    credentials
  end
end
