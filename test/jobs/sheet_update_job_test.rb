require "test_helper"
require "mocha/minitest"

class SheetUpdateJobTest < ActiveJob::TestCase
  setup do
    @invoice = Invoice.create!(
      image: { io: File.open(Rails.root.join("test/fixtures/files/test_invoice.png")), filename: "test_invoice.png", content_type: "image/png" },
      status: "processing",
      parsing_status: "completed",
      drive_upload_status: "completed",
      google_drive_url: "https://drive.google.com/file/d/file_id/view",
      google_drive_file_id: "file_id",
      extracted_data: {
        "date" => "1-Jan-2026",
        "particulars" => "Test Vendor",
        "type" => "debit",
        "classification" => "travel",
        "description" => "travel for meeting",
        "amount_inr" => "100",
        "amount_usd" => "2",
        "mode_of_transaction" => "rishi paid for it"
      }
    )
    SheetUpdateJob.any_instance.stubs(:get_google_credentials).returns(nil)
  end

  test "appends the stored Drive link in the ninth column" do
    Google::Apis::SheetsV4::SheetsService.any_instance.expects(:append_spreadsheet_value)
      .with do |_sheet_id, range, value_range, _options|
        range == "Sheet1!A:I" && value_range.values == [ [
          "1-Jan-2026", "Test Vendor", "debit", "travel", "travel for meeting", "100", "2",
          "rishi paid for it", "https://drive.google.com/file/d/file_id/view"
        ] ]
      end
      .returns(append_result)

    SheetUpdateJob.perform_now(@invoice.id)

    @invoice.reload
    assert_equal :in_sheet, @invoice.progress
    assert_equal 2, @invoice.google_sheet_row_number
  end

  test "running either job again adds no row and uploads nothing" do
    Google::Apis::SheetsV4::SheetsService.any_instance.expects(:append_spreadsheet_value).once.returns(append_result)
    Google::Apis::DriveV3::DriveService.expects(:new).never

    SheetUpdateJob.perform_now(@invoice.id)
    SheetUpdateJob.perform_now(@invoice.id)

    assert_no_enqueued_jobs do
      DriveUploadJob.perform_now(@invoice.id)
    end
  end

  test "adds no row if another job finished after this one loaded the invoice" do
    stale = Invoice.find(@invoice.id)
    @invoice.mark_sheet_update_complete!(2, "https://docs.google.com/spreadsheets/d/x")
    Invoice.stubs(:find).returns(stale)
    Google::Apis::SheetsV4::SheetsService.any_instance.expects(:append_spreadsheet_value).never

    SheetUpdateJob.perform_now(@invoice.id)
  end

  test "marks the invoice failed and retries when the append fails" do
    Google::Apis::SheetsV4::SheetsService.any_instance.expects(:append_spreadsheet_value).raises(StandardError.new("Append failed"))

    assert_enqueued_with(job: SheetUpdateJob) do
      SheetUpdateJob.perform_now(@invoice.id)
    end

    assert_equal :sheet_failed, @invoice.reload.progress
  end

  private

  def append_result
    stub(updates: stub(updated_range: "Sheet1!A2:I2"))
  end
end
