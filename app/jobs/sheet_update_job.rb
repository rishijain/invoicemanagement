require "google/apis/sheets_v4"
require "googleauth"
require "googleauth/stores/file_token_store"

class SheetUpdateJob < ApplicationJob
  queue_as :default
  retry_on StandardError, wait: 5.seconds, attempts: 3

  def perform(invoice_id)
    invoice = Invoice.find(invoice_id)

    # Skip if already completed (idempotent)
    return if invoice.sheet_update_completed?

    # Ensure Drive upload is complete
    unless invoice.drive_upload_completed?
      Rails.logger.warn "⚠️ Drive upload not complete for invoice ##{invoice.id}, skipping sheet update"
      return
    end

    # The row lock stops two jobs for one invoice (a double-clicked Save) both adding a row.
    # with_lock reloads the invoice, so the second job sees the first one's result.
    invoice.with_lock do
      next if invoice.sheet_update_completed?

      # Append to Google Sheet
      row_number, sheet_url = append_to_google_sheet(invoice)

      # Mark sheet update complete (this is the final step!)
      invoice.mark_sheet_update_complete!(row_number, sheet_url)

      Rails.logger.info "✅ Invoice ##{invoice.id} fully processed!"
    end

  rescue StandardError => e
    invoice.reload.with_lock do
      invoice.mark_step_failed!("sheet_update", e.message) unless invoice.sheet_update_completed?
    end
    raise # Re-raise to trigger retry
  end

  private

  def append_to_google_sheet(invoice)
    Rails.logger.info "📊 Appending to Google Sheet for invoice ##{invoice.id}"

    # Initialize Google Sheets service
    service = Google::Apis::SheetsV4::SheetsService.new
    service.authorization = get_google_credentials

    sheet_id = ENV.fetch("GOOGLE_SHEET_ID")

    # Prepare row data from extracted invoice data
    data = invoice.extracted_data
    row = [
      data["date"] || "",
      data["particulars"] || "",
      data["type"] || "",
      data["classification"] || "",
      data["description"] || "",
      data["amount_inr"] || "",
      data["amount_usd"] || "",
      data["mode_of_transaction"] || "",
      invoice.google_drive_url || ""
    ]

    # Append to sheet (appends to first empty row)
    range = "Sheet1!A:I"  # 9 columns: date, particulars, type, classification, description, amount_inr, amount_usd, mode_of_transaction, receipt_url
    value_range = Google::Apis::SheetsV4::ValueRange.new(values: [ row ])

    result = service.append_spreadsheet_value(
      sheet_id,
      range,
      value_range,
      value_input_option: "USER_ENTERED"
    )

    # Extract row number from updated range (e.g., "Sheet1!A2:H2" -> 2)
    row_number = result.updates.updated_range.split("!")[1].split(":")[0].scan(/\d+/)[0].to_i

    # Generate direct URL to this row in the sheet
    sheet_url = "https://docs.google.com/spreadsheets/d/#{sheet_id}/edit#gid=0&range=A#{row_number}"

    Rails.logger.info "✅ Appended to Google Sheet row #{row_number}"
    Rails.logger.info "   Particulars: #{data['particulars']}"
    Rails.logger.info "   Classification: #{data['classification']}"
    Rails.logger.info "   Amount (INR): #{data['amount_inr']}, Amount (USD): #{data['amount_usd']}"
    Rails.logger.info "   Sheet URL: #{sheet_url}"

    [ row_number, sheet_url ]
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
      scope: [
        "https://www.googleapis.com/auth/drive.file",
        "https://www.googleapis.com/auth/spreadsheets"
      ],
      refresh_token: refresh_token
    )

    # Fetch access token (will use refresh token automatically)
    credentials.fetch_access_token!

    credentials
  end
end
