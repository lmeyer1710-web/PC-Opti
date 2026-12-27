import { useEffect, useId, useMemo, useState } from "react"
import { Modal, Stack, Text, TextInput, UnstyledButton } from "@mantine/core"
import { useHotkeys } from "@mantine/hooks"
import { api } from "@/lib/api"
import { go } from "@/lib/nav"
import { describeResult, paletteItems, searchPalette, type PaletteItem } from "@/lib/palette"
import { S } from "@/lib/strings"

const KEY = "lathe.palette.recent"
const RECENT_MAX = 5

const readRecent = (): string[] => {
  try { const v = JSON.parse(localStorage.getItem(KEY) ?? "[]"); return Array.isArray(v) ? v.filter((x) => typeof x === "string").slice(0, RECENT_MAX) : [] } catch { return [] }
}
const remember = (id: string) => {
  try { localStorage.setItem(KEY, JSON.stringify([id, ...readRecent().filter((x) => x !== id)].slice(0, RECENT_MAX))) } catch { /* private mode: recent items are optional */ }
}

/** Ctrl+K: type a few words, arrow to a result, Enter. Jumps to screens and games. Search is local; nothing is sent anywhere. */
export function CommandPalette() {
  const [opened, setOpened] = useState(false)
  const [query, setQuery] = useState("")
  const [active, setActive] = useState(0)
  const [games, setGames] = useState<{ id: string; name: string; store?: string }[]>([])
  const [gamesFailed, setGamesFailed] = useState(false)
  const [recent, setRecent] = useState<string[]>([])
  const uid = useId()

  useHotkeys([["mod+K", (e) => { e.preventDefault(); setOpened(true) }]], [], true)

  useEffect(() => {
    if (!opened) return
    setQuery(""); setActive(0); setRecent(readRecent()); setGamesFailed(false)
    api.getGames().then((g) => setGames(g.map((x) => ({ id: x.id, name: x.name, store: x.store })))).catch(() => { setGames([]); setGamesFailed(true) })
  }, [opened])

  const all = useMemo(() => paletteItems({ games, actions: [] }), [games])
  const typed = query.trim().length > 0
  const results: PaletteItem[] = useMemo(() => {
    if (typed) return searchPalette(all, query)
    const last = recent.map((id) => all.find((i) => i.id === id)).filter((i): i is PaletteItem => !!i)
    return [...last, ...all.filter((i) => !last.includes(i))].slice(0, 8)
  }, [all, query, recent, typed])
  const recentCount = typed ? 0 : recent.filter((id) => all.some((i) => i.id === id)).length
  const optionId = (i: number) => `${uid}-opt-${i}`

  const choose = (item: PaletteItem) => {
    remember(item.id)
    setOpened(false)
    if (item.target.kind === "screen") go(item.target.screen)
    else if (item.target.kind === "game") go("profiles", item.target.gameId)
  }
  const onKey = (e: React.KeyboardEvent) => {
    if (e.key === "ArrowDown") { e.preventDefault(); setActive((a) => Math.min(results.length - 1, a + 1)) }
    else if (e.key === "ArrowUp") { e.preventDefault(); setActive((a) => Math.max(0, a - 1)) }
    else if (e.key === "Enter" && results[active]) { e.preventDefault(); choose(results[active]) }
  }

  return (
    <Modal opened={opened} onClose={() => setOpened(false)} title={S.commandPalette.search} size="lg" padding="md" yOffset="12vh">
      <Stack gap="sm">
        <TextInput
          data-autofocus
          role="combobox"
          aria-label={S.commandPalette.searchScreensAndGames}
          aria-expanded
          aria-controls={`${uid}-list`}
          aria-activedescendant={results[active] ? optionId(active) : undefined}
          aria-autocomplete="list"
          placeholder={S.commandPalette.typeAScreenOr}
          value={query}
          onChange={(e) => { setQuery(e.currentTarget.value); setActive(0) }}
          onKeyDown={onKey}
        />
        {gamesFailed && <Text size="sm" c="dimmed">{S.commandPalette.yourGamesCouldNot}</Text>}
        {typed && results.length === 0 && <Text size="sm" c="dimmed">Nothing matches “{query.trim()}”.</Text>}
        {recentCount > 0 && <Text size="xs" c="dimmed">{S.commandPalette.recent}</Text>}
        <Stack gap={2} id={`${uid}-list`} role="listbox" aria-label={S.commandPalette.results}>
          {results.map((item, i) => (
            <UnstyledButton
              key={item.id}
              id={optionId(i)}
              role="option"
              aria-selected={i === active}
              aria-label={describeResult(item)}
              onClick={() => choose(item)}
              onMouseEnter={() => setActive(i)}
              px="sm" py={6} bdrs="sm"
              bg={i === active ? "var(--mantine-color-default-hover)" : undefined}
            >
              <Text size="sm">{item.label}</Text>
              <Text size="xs" c="dimmed">{item.hint}</Text>
            </UnstyledButton>
          ))}
        </Stack>
      </Stack>
    </Modal>
  )
}
