import { useState } from "react"
import { DataList, Stack, Text, TextInput } from "@mantine/core"
import { costPerHour, gpuPower, money, parsePrice, savePrice, savedPrice, watts, type PowerSample } from "@/lib/powerDraw"
import { S } from "@/lib/strings"

interface Props {
  /** The recent live samples (the last minute). */
  samples: PowerSample[]
}

/**
 * What the graphics card is drawing, with a label that says what this number is not. The processor's watts are
 * shown as unavailable: reading them needs a sensor driver, which Lathe does not install.
 */
export function PowerDraw({ samples }: Props) {
  const p = gpuPower(samples)
  const [text, setText] = useState(savedPrice)
  const price = parsePrice(text)
  return (
    <Stack gap="xs">
      <Text size="sm" fw={600}>{S.powerDraw.powerDrawPartsOnly}</Text>
      <DataList withDivider labelWidth={160} maw={420}>
        <DataList.Item>
          <DataList.ItemLabel>{S.powerDraw.graphicsCard}</DataList.ItemLabel>
          <DataList.ItemValue>{p.now === null ? "Not reported by this card" : `${watts(p.now)} now, ${watts(p.average!)} on average over the last minute`}</DataList.ItemValue>
        </DataList.Item>
        <DataList.Item>
          <DataList.ItemLabel>{S.powerDraw.processor}</DataList.ItemLabel>
          <DataList.ItemValue>{S.powerDraw.unavailableItNeedsA}</DataList.ItemValue>
        </DataList.Item>
        {price !== null && p.average !== null && (
          <DataList.Item>
            <DataList.ItemLabel>{S.powerDraw.graphicsCardCost}</DataList.ItemLabel>
            <DataList.ItemValue>{money(costPerHour(p.average, price))} per hour at this draw</DataList.ItemValue>
          </DataList.Item>
        )}
      </DataList>
      <TextInput
        label={S.powerDraw.electricityPricePerKwh}
        description={S.powerDraw.inYourOwnCurrency}
        w={260}
        value={text}
        error={text.trim() !== "" && price === null ? "Use a number like 0.30" : undefined}
        onChange={(e) => { setText(e.currentTarget.value); savePrice(e.currentTarget.value) }}
      />
      <Text size="xs" c="dimmed">{S.powerDraw.theWholePcDraws}</Text>
    </Stack>
  )
}
