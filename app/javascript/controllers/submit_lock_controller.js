import { Controller } from "@hotwired/stimulus"

// Turbo re-enables the button when the response arrives; after a redirect keep it disabled until the next page shows.
export default class extends Controller {
  keepDisabled({ detail: { success, fetchResponse, formSubmission: { submitter } } }) {
    if (!success || !fetchResponse.redirected || !submitter) return

    submitter.disabled = true
    if (submitter.dataset.turboSubmitsWith) submitter.innerHTML = submitter.dataset.turboSubmitsWith
  }
}
