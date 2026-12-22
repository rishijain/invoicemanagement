require "test_helper"
require "mocha/minitest"

class InvoiceParseJobTest < ActiveJob::TestCase
  setup do
    @invoice = invoices(:one)
    @invoice.image.attach(io: File.open(Rails.root.join("test/fixtures/files/test_invoice.png")), filename: "test_invoice.png", content_type: "image/png")
    @invoice.update!(drive_upload_status: "completed")
  end

  test "reads the invoice and leaves it waiting for review" do
    InvoiceParser.any_instance.stubs(:parse).returns({ "particulars" => "Test Vendor" })

    InvoiceParseJob.perform_now(@invoice.id)

    @invoice.reload
    assert_equal "completed", @invoice.parsing_status
    assert_equal "Test Vendor", @invoice.extracted_data["particulars"]
    assert_equal :needs_review, @invoice.progress
  end

  test "records the failure and schedules a retry" do
    InvoiceParser.any_instance.stubs(:parse).raises(StandardError.new("LLM returned invalid JSON"))

    assert_enqueued_with(job: InvoiceParseJob) { InvoiceParseJob.perform_now(@invoice.id) }

    @invoice.reload
    assert_equal "failed", @invoice.parsing_status
    assert_equal :reading_failed, @invoice.progress
    assert_includes @invoice.error_message, "invalid JSON"
  end

  test "skips an invoice that was already read" do
    @invoice.update!(parsing_status: "completed")
    InvoiceParser.any_instance.expects(:parse).never

    InvoiceParseJob.perform_now(@invoice.id)
  end
end
