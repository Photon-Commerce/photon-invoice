/**
 * Extract structured data from invoices using the Photon Commerce API.
 *
 * Submits an invoice (PDF, image, Word, HTML, or email) and returns 100+
 * structured fields including vendor, line items, amounts, PO numbers,
 * due dates, GL codes, payment terms, and bank details.
 * 25+ languages supported; handwriting, stamps, and tables handled.
 *
 * Processing times (Managed Agents):
 *   Trial accounts:  up to 24 hours
 *   Production:      5 minutes to 24 hours
 *
 * AI extraction (seconds, no Managed Agents):
 *   Contact support@photoncommerce.com to activate.
 *   Once active, submit to /api/v4 instead of /api/pro.
 *
 * Requires: OkHttp 4.x, org.json
 *   implementation("com.squareup.okhttp3:okhttp:4.12.0")
 *   implementation("org.json:json:20240303")
 *
 * Docs:    https://apidocs.photoncommerce.com
 * Sandbox: https://sandbox-api.photoncommerce.com/api/v4/register (20 free calls)
 */

import okhttp3.*
import org.json.JSONObject
import java.io.File
import java.util.concurrent.TimeUnit

// Credentials — all four headers are required.
// Get yours from the dashboard at app.photoncommerce.com
const val CLIENT_ID  = "YOUR_CLIENT_ID"
const val USERNAME   = "YOUR_USERNAME"
const val API_KEY    = "YOUR_API_KEY"
const val PASSWORD   = "YOUR_PASSWORD"
const val SECRET_KEY = "YOUR_SECRET_KEY"

// Sandbox: https://sandbox-api.photoncommerce.com  (20 free calls, no card needed)
// Production: https://api.photoncommerce.com
const val BASE_URL = "https://sandbox-api.photoncommerce.com"

val client = OkHttpClient.Builder()
    .connectTimeout(30, TimeUnit.SECONDS)
    .readTimeout(30, TimeUnit.SECONDS)
    .build()

fun authBuilder(): Request.Builder = Request.Builder()
    .header("CLIENT-ID", CLIENT_ID)
    .header("AUTHORIZATION", "apikey $USERNAME:$API_KEY")
    .header("PASSWORD", PASSWORD)
    .header("SECRET-KEY", SECRET_KEY)

/**
 * Submit an invoice for extraction. Returns the photon_key for result retrieval.
 * Supply either filePath (local file) or url (publicly accessible document URL).
 */
fun submitInvoice(
    filePath: String? = null, url: String? = null,
    webhookUrl: String? = null, authToken: String? = null,
    id: String? = null, subaccount: String? = null,
    pageStart: Int? = null, pageEnd: Int? = null
): String {
    require(filePath != null || url != null) { "Provide either filePath or url." }

    // For AI extraction (seconds), replace /api/pro with /api/v4 — contact support@photoncommerce.com to activate.
    val urlBuilder = HttpUrl.parse("$BASE_URL/api/pro")!!.newBuilder()
        .addQueryParameter("doctype", "invoice")
    url?.let        { urlBuilder.addQueryParameter("url", it) }
    webhookUrl?.let { urlBuilder.addQueryParameter("webhook_url", it) }
    authToken?.let  { urlBuilder.addQueryParameter("auth_token", it) }
    id?.let         { urlBuilder.addQueryParameter("ID", it) }
    subaccount?.let { urlBuilder.addQueryParameter("subaccount", it) }
    pageStart?.let  { urlBuilder.addQueryParameter("page_start", it.toString()) }
    pageEnd?.let    { urlBuilder.addQueryParameter("page_end", it.toString()) }

    val body: RequestBody = if (filePath != null) {
        MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("pdf", File(filePath).name,
                RequestBody.create(MediaType.parse("application/octet-stream"), File(filePath)))
            .build()
    } else {
        RequestBody.create(null, ByteArray(0))
    }

    val request = authBuilder().url(urlBuilder.build()).post(body).build()
    val response = client.newCall(request).execute()
    return JSONObject(response.body()!!.string()).getString("photon_key")
}

/** Retrieve the extracted JSON for a submitted invoice. */
fun fetchResult(photonKey: String): JSONObject {
    val url = HttpUrl.parse("$BASE_URL/api/v4/json")!!.newBuilder()
        .addQueryParameter("photon_key", photonKey).build()
    val request = authBuilder().url(url).get().build()
    val response = client.newCall(request).execute()
    return JSONObject(response.body()!!.string()).optJSONObject("data") ?: JSONObject()
}

/** Poll until the extraction is complete and return the result. */
fun waitForResult(photonKey: String, pollIntervalSec: Long = 20, timeoutSec: Long = 3600): JSONObject {
    val deadline = System.currentTimeMillis() + timeoutSec * 1000
    while (System.currentTimeMillis() < deadline) {
        val result = fetchResult(photonKey)
        val status = result.optString("Status", "")
        if (status.isNotEmpty() && status != "pending" && status != "processing") return result
        println("  Status: ${status.ifEmpty { "pending" }} — retrying in ${pollIntervalSec}s...")
        Thread.sleep(pollIntervalSec * 1000)
    }
    error("Extraction not complete after ${timeoutSec}s")
}

fun main() {
    // --- Option A: submit from a local file ---
    val photonKey = submitInvoice(filePath = "invoice.pdf")

    // --- Option B: submit via a publicly accessible URL ---
    // val photonKey = submitInvoice(url = "https://example.com/invoice.pdf")

    println("Submitted. photon_key: $photonKey")
    println("Waiting for extraction to complete...")

    // Poll until ready (or pass webhookUrl to submitInvoice to receive a callback instead)
    val result = waitForResult(photonKey)

    println("\n--- Invoice Data ---")
    println("Vendor:        ${result.optString("Vendor_Name")}")
    println("Invoice No:    ${result.optString("Invoice_Number")}")
    println("Invoice Date:  ${result.optString("Date")}")
    println("Due Date:      ${result.optString("Due_Date")}")
    println("PO Number:     ${result.optString("PO_Number")}")
    println("Subtotal:      ${result.optString("Subtotal")}")
    println("Tax:           ${result.optString("Tax")}")
    println("Total:         ${result.optString("Total")} ${result.optString("Currency_Code")}")
    println("Payment Terms: ${result.optString("Payment_Terms")}")

    println("\n--- Line Items ---")
    val lineItems = result.optJSONArray("Line_Items")
    if (lineItems != null) {
        for (i in 0 until lineItems.length()) {
            val item = lineItems.getJSONObject(i)
            println("  Line ${item.opt("Line")}: ${item.opt("Description")} — " +
                    "Qty ${item.opt("QTY")} x ${item.opt("Price")} = ${item.opt("Amount")}")
        }
    }
}
