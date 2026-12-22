require "test_helper"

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

  test "should show editable fields and approve on the needs review list" do
    invoice = Invoice.create!(
      image: fixture_file_upload("test_invoice.png", "image/png"),
      drive_upload_status: "completed", parsing_status: "completed",
      extracted_data: { "particulars" => "Test Vendor", "mode_of_transaction" => "rupali paid for it" }
    )
    form_id = ActionView::RecordIdentifier.dom_id(invoice, :approve)

    get invoices_url(progress: "needs_review")
    assert_select "th", { text: "Status", count: 0 }
    assert_select "th", { text: "Uploaded on", count: 0 }
    assert_select "input[form=?][value=?]", form_id, "Test Vendor"
    assert_select "select[form=?] option[selected]", form_id, "rupali paid for it"
    assert_select "form##{form_id}[action=?]", invoice_path(invoice, from: "needs_review")

    assert_enqueued_with(job: SheetUpdateJob, args: [ invoice.id ]) do
      patch invoice_url(invoice, from: "needs_review"), params: { invoice: { extracted_data: { particulars: "Fixed Vendor" } } }
    end

    assert_redirected_to invoices_path(progress: "needs_review")
    assert_equal "Fixed Vendor", invoice.reload.extracted_data["particulars"]
    follow_redirect!
    assert_match "approved and queued", response.body
  end

  # Test GET #new
  test "should get new invoice form" do
    get new_invoice_url
    assert_response :success
    assert_select "form[action=?]", invoices_path
  end

  # Test POST #create with several images
  test "should create one invoice and one Drive upload job per image" do
    files = [ fixture_file_upload("test_invoice.png", "image/png"), fixture_file_upload("test_invoice.png", "image/png") ]

    assert_difference("Invoice.count", 2) do
      assert_enqueued_jobs 2, only: DriveUploadJob do
        post invoices_url, params: { images: files }
      end
    end

    assert_no_enqueued_jobs only: InvoiceParseJob
    assert Invoice.last.image.attached?
    assert_equal "pending", Invoice.last.drive_upload_status
    assert_redirected_to review_invoices_path
  end

  test "should not create invoices without images" do
    assert_no_difference("Invoice.count") do
      post invoices_url
    end

    assert_redirected_to new_invoice_path
  end

  # Test GET #review
  test "should show invoices awaiting review with a link to the image" do
    ready = Invoice.create!(
      image: fixture_file_upload("test_invoice.png", "image/png"),
      drive_upload_status: "completed", parsing_status: "completed",
      google_drive_url: "https://drive.google.com/file/d/abc/view",
      extracted_data: { "particulars" => "Test Vendor" }
    )
    Invoice.create!(image: fixture_file_upload("test_invoice.png", "image/png"), drive_upload_status: "completed")
    failed = Invoice.create!(image: fixture_file_upload("test_invoice.png", "image/png"), drive_upload_status: "failed", status: "failed", error_message: "boom")

    get review_invoices_url
    assert_response :success
    assert_select "section##{ActionView::RecordIdentifier.dom_id(ready)}" do
      assert_select "input[value=?]", "Test Vendor"
      assert_select "a[href=?][target=_blank]", "https://drive.google.com/file/d/abc/view"
    end
    assert_select "section", 1
    assert_match "1 more invoice still being saved", response.body
    assert_match "boom", response.body
    assert_select "form[action=?]", retry_invoice_path(failed)
  end

  test "should retry a failed step" do
    invoice = Invoice.create!(image: fixture_file_upload("test_invoice.png", "image/png"), drive_upload_status: "failed", status: "failed", error_message: "boom")

    assert_enqueued_with(job: DriveUploadJob, args: [ invoice.id ]) do
      post retry_invoice_url(invoice)
    end

    invoice.reload
    assert_equal "pending", invoice.drive_upload_status
    assert_nil invoice.error_message
  end

  # Test GET #show
  test "should show invoice with extracted data" do
    invoice = Invoice.create!(
      image: fixture_file_upload("test_invoice.png", "image/png"),
      drive_upload_status: "completed",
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

  test "should not show a type field" do
    invoice = Invoice.create!(
      image: fixture_file_upload("test_invoice.png", "image/png"),
      drive_upload_status: "completed",
      parsing_status: "completed",
      extracted_data: { "type" => "debit" }
    )

    get invoice_url(invoice)
    assert_select "[name=?]", "invoice[extracted_data][type]", 0
  end

  # Test PATCH #update
  test "should approve invoice and enqueue the sheet update" do
    invoice = Invoice.create!(
      image: fixture_file_upload("test_invoice.png", "image/png"),
      status: "pending",
      drive_upload_status: "completed",
      parsing_status: "completed",
      extracted_data: { "particulars" => "Old Vendor" }
    )

    assert_enqueued_with(job: SheetUpdateJob, args: [ invoice.id ]) do
      patch invoice_url(invoice, from: "review"), params: {
        invoice: {
          extracted_data: {
            date: "2-Feb-2025",
            particulars: "Updated Vendor",
            type: "Personal"
          }
        }
      }
    end

    invoice.reload
    assert_equal "Updated Vendor", invoice.extracted_data["particulars"]
    assert_equal "debit", invoice.extracted_data["type"]
    assert_equal "processing", invoice.status
    assert_redirected_to review_invoices_path
  end

  test "should not approve an invoice twice" do
    invoice = Invoice.create!(
      image: fixture_file_upload("test_invoice.png", "image/png"),
      status: "processing", drive_upload_status: "completed", parsing_status: "completed"
    )

    assert_no_enqueued_jobs do
      patch invoice_url(invoice), params: { invoice: { extracted_data: { particulars: "X" } } }
    end
  end

  # Test GET #thank_you (legacy page)
  test "should get thank you page" do
    get thank_you_invoices_url
    assert_response :success
  end
end
