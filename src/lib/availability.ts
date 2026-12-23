// "Can Lathe do or read this on this PC?" One answer with one set of words, shared by every screen. The four states are
// never mixed up and none of them is shown as a good or bad result. The words mirror the backend's `Availability::text`.
export type Availability =
  | { state: "available"; because?: undefined }
  | { state: "notMeasured"; because: string }
  | { state: "notAvailable"; because: string }
  | { state: "needsAdmin"; because?: undefined }

export const availabilityText = (a: Availability): string => {
  switch (a.state) {
    case "available": return "Available on this PC."
    case "notMeasured": return `Not measured: ${a.because}`
    case "notAvailable": return `Not available on this PC, because ${a.because}.`
    case "needsAdmin": return "Needs administrator rights. Run Lathe as administrator to check this."
  }
}
