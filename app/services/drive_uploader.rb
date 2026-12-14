require "google/apis/drive_v3"
require "googleauth"
require "googleauth/stores/file_token_store"
require "timeout"

# Uploads an invoice's image to Google Drive and stores the link on the invoice.
# Used when the image is received and again by DriveUploadJob if that failed.
class DriveUploader
  def initialize(invoice)
    @invoice = invoice
  end

  # timeout: seconds allowed for all the Google calls together (nil for no limit)
  def upload(timeout: nil)
    drive_url, file_id = Timeout.timeout(timeout) { upload_to_google_drive }
    @invoice.mark_drive_upload_complete!(drive_url, file_id)
  end

  private

  def upload_to_google_drive
    Rails.logger.info "☁️ Uploading image to Google Drive for invoice ##{@invoice.id}"

    # Initialize Google Drive service
    service = Google::Apis::DriveV3::DriveService.new
    service.authorization = get_google_credentials

    # Prepare file metadata
    folder_id = ENV.fetch("GOOGLE_DRIVE_FOLDER_ID")

    # The image is uploaded before it is read, so the name can't use extracted data.
    # Ids repeat across local and production, which share a folder, hence the random part.
    filename = "Invoice #{@invoice.id} - #{SecureRandom.uuid}.jpg"

    file_metadata = {
      name: filename,
      parents: [ folder_id ]
    }

    # Upload the file
    @invoice.image.open do |file|
      uploaded_file = service.create_file(
        file_metadata,
        fields: "id, webViewLink, webContentLink",
        upload_source: file.path,
        content_type: @invoice.image.content_type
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
