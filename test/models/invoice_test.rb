require "test_helper"

class InvoiceTest < ActiveSupport::TestCase
  # test "the truth" do
  #   assert true
  # end

  test "awaiting_review has only read, unapproved invoices that did not fail" do
    image = -> { { io: File.open(Rails.root.join("test/fixtures/files/test_invoice.png")), filename: "a.png", content_type: "image/png" } }
    ready = Invoice.create!(image: image.call, drive_upload_status: "completed", parsing_status: "completed")
    Invoice.create!(image: image.call, drive_upload_status: "completed", parsing_status: "pending")
    Invoice.create!(image: image.call, parsing_status: "completed", status: "processing")
    Invoice.create!(image: image.call, parsing_status: "completed", drive_upload_status: "failed", status: "failed")

    assert_equal [ ready ], Invoice.awaiting_review.to_a
  end

  test "progress reflects where the invoice stands" do
    {
      needs_review: { drive_upload_status: "completed", parsing_status: "completed", status: "pending" },
      uploading: { parsing_status: "completed", status: "processing" },
      reading_failed: { parsing_status: "failed", status: "processing" },
      drive_failed: { parsing_status: "completed", drive_upload_status: "failed", status: "failed" },
      sheet_failed: { parsing_status: "completed", drive_upload_status: "completed", sheet_update_status: "failed", status: "failed" },
      in_sheet: { parsing_status: "completed", sheet_update_status: "completed", status: "processing" },
      reading: { drive_upload_status: "completed", parsing_status: "pending", status: "pending" },
      saving_to_drive: { drive_upload_status: "pending", parsing_status: "pending", status: "pending" }
    }.each do |expected, attributes|
      assert_equal expected, Invoice.new(attributes).progress
    end
  end
end
