/** The parts of this PC by model name, as the desktop app returns them (names only: no serials, MACs or IPs). */
export interface DeviceGroup {
  key: string
  label: string
  /** False when this list could not be read. Then `names` is empty and that means "not checked", never "none". */
  checked: boolean
  names: string[]
}

export interface DeviceInventory {
  /** False when the whole inventory was not read. */
  checked: boolean
  groups: DeviceGroup[]
}

/** Invented models for stories and the browser preview. Never shown as if it were this PC. */
export const sampleInventory: DeviceInventory = {
  checked: true,
  groups: [
    { key: "gpu", label: "Graphics", checked: true, names: ["NVIDIA GeForce RTX 4070"] },
    { key: "monitors", label: "Monitors", checked: true, names: ["Dell S2721DGF", "LG 27GL850"] },
    { key: "audio", label: "Audio", checked: true, names: ["Realtek High Definition Audio", "NVIDIA High Definition Audio"] },
    { key: "usb_controllers", label: "USB controllers", checked: true, names: ["AMD USB 3.10 eXtensible Host Controller"] },
    { key: "drives", label: "Drives", checked: true, names: ["Samsung SSD 980 PRO 1TB", "WDC WD20EZAZ-00GGJB0"] },
    { key: "network", label: "Network adapters", checked: false, names: [] },
  ],
}
