require "test_helper"

class InvoiceTest < ActiveSupport::TestCase
  # test "the truth" do
  #   assert true
  # end

  test "progress reflects where the invoice stands" do
    {
      needs_review: { parsing_status: "completed", status: "pending" },
      uploading: { parsing_status: "completed", status: "processing" },
      reading_failed: { parsing_status: "failed", status: "processing" },
      drive_failed: { parsing_status: "completed", drive_upload_status: "failed", status: "failed" },
      sheet_failed: { parsing_status: "completed", drive_upload_status: "completed", sheet_update_status: "failed", status: "failed" },
      in_sheet: { parsing_status: "completed", sheet_update_status: "completed", status: "processing" },
      not_read: { parsing_status: "pending", status: "processing" }
    }.each do |expected, attributes|
      assert_equal expected, Invoice.new(attributes).progress
    end
  end
end
