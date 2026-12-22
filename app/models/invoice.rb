class Invoice < ApplicationRecord
  has_one_attached :image

  validates :image, presence: true

  # Overall status enum
  enum :status, {
    pending: "pending",
    processing: "processing",
    completed: "completed",
    failed: "failed"
  }, default: :pending, prefix: true

  # Individual step status enums
  enum :parsing_status, {
    pending: "pending",
    processing: "processing",
    completed: "completed",
    failed: "failed"
  }, default: :pending, prefix: :parsing

  enum :drive_upload_status, {
    pending: "pending",
    processing: "processing",
    completed: "completed",
    failed: "failed"
  }, default: :pending, prefix: :drive_upload

  enum :sheet_update_status, {
    pending: "pending",
    processing: "processing",
    completed: "completed",
    failed: "failed"
  }, default: :pending, prefix: :sheet_update

  # Scopes
  scope :ready_for_drive_upload, -> { where(drive_upload_status: "pending") }
  scope :ready_for_parsing, -> { where(drive_upload_status: "completed", parsing_status: "pending") }
  scope :ready_for_sheet_update, -> { where(parsing_status: "completed", sheet_update_status: "pending") }
  scope :fully_completed, -> { where(sheet_update_status: "completed", status: "completed") }

  # Read, but not yet approved by the user (same as progress == :needs_review)
  scope :awaiting_review, -> {
    where(parsing_status: "completed", status: "pending")
      .where.not(drive_upload_status: "failed")
      .where.not(sheet_update_status: %w[completed failed])
  }

  # Where an invoice stands, as shown on the list page
  PROGRESS_LABELS = {
    in_sheet: "Added to sheet",
    needs_review: "Needs review",
    uploading: "Adding to sheet",
    saving_to_drive: "Saving to Drive",
    reading: "Reading",
    reading_failed: "Reading failed",
    drive_failed: "Drive upload failed",
    sheet_failed: "Sheet update failed"
  }.freeze

  # Still waiting on a background job, so there is nothing to review yet
  PREPARING = %i[saving_to_drive reading].freeze
  FAILED_BEFORE_REVIEW = %i[drive_failed reading_failed].freeze

  # Based mainly on the step columns, because a failed read doesn't set the overall status
  def progress
    if sheet_update_completed? then :in_sheet
    elsif parsing_failed? then :reading_failed
    elsif drive_upload_failed? then :drive_failed
    elsif sheet_update_failed? then :sheet_failed
    elsif !drive_upload_completed? && !parsing_completed? then :saving_to_drive
    elsif !parsing_completed? then :reading
    elsif status_pending? then :needs_review
    else :uploading
    end
  end

  # Helper methods
  def mark_parsing_complete!(data)
    update!(
      extracted_data: data,
      parsing_status: "completed",
      status: "pending", # back to waiting for review if an earlier attempt failed
      error_message: nil
    )
  end

  def mark_drive_upload_complete!(url, file_id)
    update!(
      google_drive_url: url,
      google_drive_file_id: file_id,
      drive_upload_status: "completed"
    )
  end

  def mark_sheet_update_complete!(row_number, sheet_url)
    update!(
      google_sheet_row_number: row_number,
      google_sheet_url: sheet_url,
      sheet_update_status: "completed",
      status: "completed",
      error_message: nil,
      processed_at: Time.current
    )
  end

  def mark_step_failed!(step, error)
    status_field = "#{step}_status"
    update!(
      status_field => "failed",
      status: "failed",
      error_message: error
    )
  end

  def all_steps_completed?
    parsing_completed? && drive_upload_completed? && sheet_update_completed?
  end
end
