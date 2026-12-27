import { useEffect, useRef, useState } from "react"
import { Alert, Button, SegmentedControl, Slider, Stack, Text } from "@mantine/core"
import { Metric } from "@/components/Metric"
import { PageHeader } from "@/components/PageHeader"
import { subscribeTelemetry } from "@/lib/api"
import { DEFAULT_GAIN, MAX_GAIN, Sonifier, tickRate } from "@/lib/sonify"
import { S } from "@/lib/strings"

type Part = "cpu" | "gpu"

export function TempSound() {
  const son = useRef(new Sonifier())
  const [on, setOn] = useState(false)
  const [part, setPart] = useState<Part>("cpu")
  const [temp, setTemp] = useState<number | null>(null)
  const [volume, setVolume] = useState(Math.round((DEFAULT_GAIN / MAX_GAIN) * 100))
  const partRef = useRef(part)
  partRef.current = part

  useEffect(() => subscribeTelemetry((t) => {
    const v = partRef.current === "cpu" ? t.cpuTemp : t.gpuTemp
    setTemp(v); son.current.setTemp(v)
  }), [])
  useEffect(() => { son.current.setTemp(null); setTemp(null) }, [part])
  useEffect(() => { son.current.setVolume((volume / 100) * MAX_GAIN) }, [volume])
  useEffect(() => { const s = son.current; return () => s.stop() }, [])

  const toggle = () => { if (on) son.current.stop(); else son.current.start(); setOn(!on) }
  const rate = tickRate(temp)

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title={S.tempSound.temperatureSound}
        context={on ? (temp === null ? "Waiting for a temperature reading." : "Listen: faster and higher means warmer.") : "Hear your temperature as a quiet tick. Off until you start it."}
        actions={<Button onClick={toggle}>{on ? "Stop" : "Start"}</Button>}
      />
      <SegmentedControl value={part} onChange={(v) => setPart(v as Part)} data={[{ label: "Processor", value: "cpu" }, { label: "Graphics card", value: "gpu" }]} />
      <Metric value={temp} unit=" °C" label={part === "cpu" ? "Processor" : "Graphics card"} size="lg" />
      <Metric value={rate > 0 ? rate : null} decimals={1} unit=" ticks a second" label={S.tempSound.tickRate} />
      <Stack gap={4} maw={320}>
        <Text size="sm">{S.tempSound.volumeCappedLow}</Text>
        <Slider value={volume} onChange={setVolume} min={0} max={100} label={null} aria-label={S.tempSound.volume} />
      </Stack>
      <Alert color="gray" variant="light" title={S.tempSound.whatThisIs}>
        <Text size="sm">{S.tempSound.oneTickASecond}</Text>
      </Alert>
    </Stack>
  )
}
