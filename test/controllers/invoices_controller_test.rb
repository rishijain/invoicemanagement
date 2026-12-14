require "test_helper"
require "mocha/minitest"

class InvoicesControllerTest < ActionDispatch::IntegrationTest
  setup do
    # Clean up any existing invoices to ensure test isolation
    Invoice.destroy_all

    # Stub the InvoiceParser to avoid calling Anthropic API in tests
    InvoiceParser.any_instance.stubs(:parse).returns({
      "date" => "1-Jan-2025",
      "particulars" => "Test Vendor",
      "type" => "Business Expense",
      "classification" => "Office Supplies",
      "description" => "Test description",
      "amount_inr" => "1000",
      "amount_usd" => "12",
      "mode_of_transaction" => "Credit Card"
    })

    # Stub Google Drive
    DriveUploader.any_instance.stubs(:get_google_credentials).returns(nil)
    Google::Apis::DriveV3::DriveService.any_instance.stubs(:create_file).returns(
      stub(id: "file_id", web_view_link: "https://drive.google.com/file/d/file_id/view")
    )
  end

  # Test GET #index
  test "should list invoices with their progress and filter them" do
    image = -> { fixture_file_upload("test_invoice.png", "image/png") }
    uploaded = Invoice.create!(image: image.call, parsing_status: "completed", sheet_update_status: "completed", status: "completed")
    unread = Invoice.create!(image: image.call, parsing_status: "failed", status: "processing", error_message: "LLM returned invalid JSON")

    get invoices_url
    assert_response :success
    assert_select "tr##{ActionView::RecordIdentifier.dom_id(uploaded)}", /Added to sheet/
    assert_select "tr##{ActionView::RecordIdentifier.dom_id(unread)}", /Reading failed\s+LLM returned invalid JSON/

    get invoices_url(progress: "reading_failed")
    assert_select "tbody tr", 1
  end

  # Test GET #new
  test "should get new invoice form" do
    get new_invoice_url
    assert_response :success
    assert_select "form[action=?]", invoices_path
  end

  # Test POST #create with valid parameters
  test "should create invoice with valid image and parse immediately" do
    file = fixture_file_upload("test_invoice.png", "image/png")

    assert_difference("Invoice.count", 1) do
      post invoices_url, params: { invoice: { image: file } }
    end

    invoice = Invoice.last
    assert invoice.image.attached?, "Image should be attached"
    assert_equal "pending", invoice.status
    assert_equal "completed", invoice.parsing_status
    assert_not_empty invoice.extracted_data
    assert_redirected_to invoice_path(invoice)
  end

  test "should upload to Drive once before reading, without enqueuing upload jobs" do
    order = sequence("create")
    Google::Apis::DriveV3::DriveService.any_instance.expects(:create_file).once
      .with(has_entry(:parents, [ ENV.fetch("GOOGLE_DRIVE_FOLDER_ID") ]), anything)
      .returns(stub(id: "file_id", web_view_link: "https://drive.google.com/file/d/file_id/view"))
      .in_sequence(order)
    InvoiceParser.any_instance.expects(:parse).returns({ "particulars" => "Test Vendor" }).in_sequence(order)

    upload_invoice

    invoice = Invoice.last
    assert_equal "https://drive.google.com/file/d/file_id/view", invoice.google_drive_url
    assert_equal "file_id", invoice.google_drive_file_id
    assert_equal "completed", invoice.drive_upload_status
    assert_equal "pending", invoice.status
    assert_equal :needs_review, invoice.progress
    assert_no_enqueued_jobs only: [ DriveUploadJob, SheetUpdateJob ]
    assert_no_match(/Drive upload failed/, flash[:notice])
  end

  test "should keep the Drive link when reading fails" do
    InvoiceParser.any_instance.stubs(:parse).raises(StandardError.new("LLM returned invalid JSON"))

    upload_invoice

    invoice = Invoice.last
    assert_redirected_to new_invoice_path
    assert_equal "https://drive.google.com/file/d/file_id/view", invoice.google_drive_url
    assert_equal "file_id", invoice.google_drive_file_id
    assert_equal "failed", invoice.parsing_status
    assert_equal "LLM returned invalid JSON", invoice.error_message
    assert_equal :reading_failed, invoice.progress
  end

  test "should still read the invoice when the Drive upload fails" do
    Google::Apis::DriveV3::DriveService.any_instance.stubs(:create_file).raises(StandardError.new("Drive is down"))

    upload_invoice

    assert_upload_left_pending
  end

  test "should still read the invoice when Google credentials are missing" do
    DriveUploader.any_instance.unstub(:get_google_credentials)
    token = ENV.delete("GOOGLE_OAUTH_REFRESH_TOKEN")

    upload_invoice

    assert_upload_left_pending
  ensure
    ENV["GOOGLE_OAUTH_REFRESH_TOKEN"] = token
  end

  test "should report the parse error when both the upload and reading fail" do
    Google::Apis::DriveV3::DriveService.any_instance.stubs(:create_file).raises(StandardError.new("Drive is down"))
    InvoiceParser.any_instance.stubs(:parse).raises(StandardError.new("LLM returned invalid JSON"))

    upload_invoice

    invoice = Invoice.last
    assert_redirected_to new_invoice_path
    assert_equal "LLM returned invalid JSON", invoice.error_message
    assert_equal :reading_failed, invoice.progress
  end

  test "should show that an unsaved invoice is in Drive but not in the sheet" do
    upload_invoice
    follow_redirect!

    assert_select "body", /Image saved to Google Drive/
    assert_select "body", { text: /Uploaded to Google Drive and Sheets/, count: 0 }
    assert_select "a[href=?]", "https://drive.google.com/file/d/file_id/view"
  end

  test "should show that a finished invoice is in Drive and Sheets" do
    invoice = Invoice.create!(
      image: fixture_file_upload("test_invoice.png", "image/png"),
      parsing_status: "completed",
      sheet_update_status: "completed",
      google_drive_url: "https://drive.google.com/file/d/file_id/view",
      extracted_data: {}
    )

    get invoice_url(invoice)

    assert_select "body", /Uploaded to Google Drive and Sheets/
    assert_select "body", { text: /Image saved to Google Drive/, count: 0 }
  end

  # Test POST #create with invalid parameters
  test "should not create invoice without image" do
    assert_no_difference("Invoice.count") do
      post invoices_url, params: { invoice: { image: nil } }
    end

    assert_response :unprocessable_entity
  end

  # Test GET #show
  test "should show invoice with extracted data" do
    invoice = Invoice.create!(
      image: fixture_file_upload("test_invoice.png", "image/png"),
      status: "processing",
      parsing_status: "completed",
      extracted_data: {
        "date" => "1-Jan-2025",
        "particulars" => "Test Vendor"
      }
    )

    get invoice_url(invoice)
    assert_response :success
    assert_select "input[value=?]", "Test Vendor"
  end

  test "should select debit in the type dropdown" do
    invoice = Invoice.create!(
      image: fixture_file_upload("test_invoice.png", "image/png"),
      parsing_status: "completed",
      extracted_data: { "type" => "debit" }
    )

    get invoice_url(invoice)
    assert_select "select[name=?] option[selected][value=?]", "invoice[extracted_data][type]", "debit"
  end

  # Test PATCH #update
  test "should update invoice and enqueue background jobs" do
    invoice = Invoice.create!(
      image: fixture_file_upload("test_invoice.png", "image/png"),
      status: "processing",
      parsing_status: "completed",
      extracted_data: { "particulars" => "Old Vendor" }
    )

    assert_enqueued_with(job: DriveUploadJob) do
      patch invoice_url(invoice), params: {
        invoice: {
          extracted_data: {
            date: "2-Feb-2025",
            particulars: "Updated Vendor",
            type: "Business Expense"
          }
        }
      }
    end

    invoice.reload
    assert_equal "Updated Vendor", invoice.extracted_data["particulars"]
    assert_redirected_to invoice_path(invoice)
  end

  # Test GET #thank_you (legacy page)
  test "should get thank you page" do
    get thank_you_invoices_url
    assert_response :success
  end

  private

  def upload_invoice
    post invoices_url, params: { invoice: { image: fixture_file_upload("test_invoice.png", "image/png") } }
  end

  def assert_upload_left_pending
    invoice = Invoice.last
    assert_redirected_to invoice_path(invoice)
    assert_equal "completed", invoice.parsing_status
    assert_equal "pending", invoice.drive_upload_status
    assert_equal "pending", invoice.status
    assert_equal :needs_review, invoice.progress
    assert_nil invoice.error_message
    assert_match "Google Drive upload failed and will be retried when you save", flash[:notice]
  end
end
