use serde::Deserialize;
use serde_json::Value;
use std::collections::HashMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FactState {
    Ok,
    NotSet,
    Denied,
    Unsupported,
    Timeout,
    Error,
}

impl FactState {
    /// Read, or read and found to be absent (so Windows uses its default).
    pub fn is_read(self) -> bool {
        matches!(self, FactState::Ok | FactState::NotSet)
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Privacy {
    Send,
    Replace,
    /// Also what a missing or unknown value means, so forgetting to classify a fact keeps it private.
    #[default]
    #[serde(other)]
    LocalOnly,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Fact {
    pub id: String,
    #[serde(default)]
    pub value: Option<Value>,
    pub state: FactState,
    #[serde(default)]
    pub source: String,
    #[serde(default)]
    pub read_at: Option<String>,
    #[serde(default)]
    pub observed_at: Option<String>,
    #[serde(default)]
    pub privacy: Privacy,
    /// "none": checked, no policy sets it. "set": a policy sets it. Absent: not checked.
    #[serde(default)]
    pub policy: Option<String>,
    #[serde(default)]
    pub note: Option<String>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct FactFile {
    pub format: String,
    pub version: u32,
    #[serde(default)]
    pub synthetic: bool,
    pub facts: Vec<Fact>,
    /// One entry per collector, including the ones that failed. Old files have none.
    #[serde(default)]
    pub collectors: Vec<CollectorStatus>,
    /// About the scan itself. Old files have none.
    #[serde(default)]
    pub scan: ScanMeta,
}

#[derive(Clone, Debug, Default, Deserialize)]
pub struct ScanMeta {
    /// True when the scan was stopped before it finished: what is there was read, the rest was not measured.
    #[serde(default)]
    pub partial: bool,
}

/// How one collector finished. A collector that is not `ok` leaves its facts missing: they were not measured.
#[derive(Clone, Debug, Default, Deserialize)]
pub struct CollectorStatus {
    #[serde(default)]
    pub id: String,
    /// `ok`, `error`, `timeout` or `skipped` (the scan ran out of time before it started).
    #[serde(default)]
    pub state: String,
    /// How long it took, in milliseconds.
    #[serde(default)]
    pub ms: u64,
    /// Why it did not finish, in the collector's own words. Cleaned before it is shown.
    #[serde(default)]
    pub note: Option<String>,
    /// Fact ids it should write; a trailing `*` matches the rest of the name.
    #[serde(default)]
    pub owns: Vec<String>,
}

impl CollectorStatus {
    pub(crate) fn owns_id(&self, id: &str) -> bool {
        self.owns.iter().any(|o| match o.strip_suffix('*') {
            Some(prefix) => id.starts_with(prefix),
            None => o == id,
        })
    }
}

/// Seconds since 1970-01-01 UTC.
pub type Time = i64;

/// "2026-12-22T12:00:00Z" to seconds. Only this exact layout, which is what the collector writes.
pub fn parse_time(s: &str) -> Option<Time> {
    let b = s.as_bytes();
    if b.len() != 20 || b[4] != b'-' || b[7] != b'-' || b[10] != b'T' || b[13] != b':' || b[16] != b':' || b[19] != b'Z' {
        return None;
    }
    let n = |a: usize, z: usize| s.get(a..z)?.parse::<i64>().ok();
    let (y, mo, d, h, mi, se) = (n(0, 4)?, n(5, 7)?, n(8, 10)?, n(11, 13)?, n(14, 16)?, n(17, 19)?);
    if !(1..=12).contains(&mo) || d < 1 || h > 23 || mi > 59 || se > 60 {
        return None;
    }
    // A real calendar day: no 30 February, no 31 April.
    let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
    let in_month = match mo {
        4 | 6 | 9 | 11 => 30,
        2 if leap => 29,
        2 => 28,
        _ => 31,
    };
    if d > in_month {
        return None;
    }
    // Days from the civil date (Howard Hinnant's algorithm).
    let (y, m) = if mo <= 2 { (y - 1, mo + 9) } else { (y, mo - 3) };
    let era = y.div_euclid(400);
    let yoe = y.rem_euclid(400);
    let doy = (153 * m + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + doe - 719_468;
    Some(days * 86_400 + h * 3_600 + mi * 60 + se)
}

/// One event of an event group.
#[derive(Clone, Debug)]
pub struct Record {
    pub at: Time,
    pub data: HashMap<String, String>,
    /// Position in the fact's record list, newest first. This is what "fact@N" refers to.
    pub index: usize,
}

/// Read access to the facts of one scan.
pub struct Facts<'a> {
    by_id: HashMap<&'a str, &'a Fact>,
    pub now: Time,
    collectors: &'a [CollectorStatus],
    /// Ids that were looked up with `get` (and so with `value`, `records` and the rest). Lets a test see which
    /// facts the rules really read.
    touched: std::cell::RefCell<std::collections::BTreeSet<&'a str>>,
}

impl<'a> Facts<'a> {
    pub fn new(file: &'a FactFile, now: Time) -> Facts<'a> {
        Facts { by_id: file.facts.iter().map(|f| (f.id.as_str(), f)).collect(), now, collectors: &file.collectors, touched: Default::default() }
    }

    /// How the collector that owns this fact finished, if it did not finish `ok`: `timeout`, `skipped` or `error`.
    pub fn collector_problem(&self, id: &str) -> Option<&str> {
        self.collectors.iter().find(|c| !c.state.is_empty() && c.state != "ok" && c.owns_id(id)).map(|c| c.state.as_str())
    }

    pub fn get(&self, id: &str) -> Option<&'a Fact> {
        let (key, fact) = self.by_id.get_key_value(id)?;
        self.touched.borrow_mut().insert(key);
        Some(*fact)
    }

    /// Whether the scan holds this fact at all. Like `unread_ids`, it does not count as looking at the fact.
    pub fn exists(&self, id: &str) -> bool {
        self.by_id.contains_key(id)
    }

    /// Ids of facts that were not read. Does not count as looking at them: it is how the report lists what it could not check.
    pub fn unread_ids(&self) -> Vec<String> {
        self.by_id.iter().filter(|(_, x)| !x.state.is_read()).map(|(id, _)| id.to_string()).collect()
    }

    /// The ids of every fact looked up so far, sorted.
    pub fn touched(&self) -> Vec<String> {
        self.touched.borrow().iter().map(|s| s.to_string()).collect()
    }

    pub fn ids(&self) -> impl Iterator<Item = &&'a str> {
        self.by_id.keys()
    }

    /// The value, only if the fact was read and has one.
    pub fn value(&self, id: &str) -> Option<&'a Value> {
        let f = self.get(id)?;
        if f.state == FactState::Ok { f.value.as_ref() } else { None }
    }

    pub fn number(&self, id: &str) -> Option<i64> {
        self.value(id)?.as_i64()
    }

    pub fn text(&self, id: &str) -> Option<&'a str> {
        self.value(id)?.as_str()
    }

    pub fn flag(&self, id: &str) -> Option<bool> {
        self.value(id)?.as_bool()
    }

    pub fn time(&self, id: &str) -> Option<Time> {
        parse_time(self.text(id)?)
    }

    /// Whether the fact is there and was read (a value, or known to be absent).
    /// Whether the fact was read during this scan: it has a read time, not in the future and at most `max_age`
    /// seconds old. A fact with no read time was not read in this scan.
    pub fn fresh(&self, id: &str, max_age: i64) -> bool {
        let Some(at) = self.get(id).and_then(|f| f.read_at.as_deref()).and_then(parse_time) else { return false };
        let age = self.now - at;
        (-5 * 60..=max_age).contains(&age)
    }

    /// Whether the fact says when it was observed and that time is inside the last `days` days (a few minutes of
    /// slack into the future, as for events). A fact with no observation time cannot be dated, so it is not recent.
    pub fn observed_within(&self, id: &str, days: i64) -> bool {
        let Some(at) = self.get(id).and_then(|f| f.observed_at.as_deref()).and_then(parse_time) else { return false };
        (-5 * 60..=days * 86_400).contains(&(self.now - at))
    }

    pub fn is_read(&self, id: &str) -> bool {
        self.get(id).is_some_and(|f| f.state.is_read())
    }

    /// One event of a group fact by its position, if it is inside the `days` window. Reads that one event, so a
    /// finding that cites thousands of events does not parse the whole group once for each.
    pub fn record(&self, id: &str, index: usize, days: i64) -> Option<Record> {
        let r = self.value(id)?.get("records")?.as_array()?.get(index)?;
        self.parse_record(r, index, days)
    }

    fn parse_record(&self, r: &serde_json::Value, index: usize, days: i64) -> Option<Record> {
        let at = parse_time(r.get("at")?.as_str()?)?;
        // Older than the window, or dated in the future (a wrong clock): not evidence. A few minutes of slack
        // covers a clock that is slightly ahead of the one judging the scan.
        if self.now - at > days * 86_400 || at - self.now > 5 * 60 {
            return None;
        }
        let data = r.get("data").and_then(|d| d.as_object()).map(|o| o.iter().filter_map(|(k, v)| Some((k.clone(), v.as_str()?.to_string()))).collect()).unwrap_or_default();
        Some(Record { at, data, index })
    }

    /// The events of a group fact from the last `days` days, newest first, with their positions.
    /// A fact that was not read has no events here; check [`Facts::is_read`] before relying on "none".
    pub fn records(&self, id: &str, days: i64) -> Vec<Record> {
        let Some(list) = self.value(id).and_then(|v| v.get("records")).and_then(|r| r.as_array()) else { return vec![] };
        list.iter().enumerate().filter_map(|(index, r)| self.parse_record(r, index, days)).collect()
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn parse_time_accepts_real_moments_only() {
        assert_eq!(parse_time("1970-01-01T00:00:00Z"), Some(0));
        assert_eq!(parse_time("2026-12-22T12:00:00Z").map(|t| t % 86_400), Some(43_200));
        assert!(parse_time("2028-02-29T00:00:00Z").is_some(), "a leap day");
        for bad in [
            "", "2026-12-22", "2026-12-22T12:00:00", "2026-12-22 12:00:00Z", "2026-12-22T12:00:00.5Z", " 2026-12-22T12:00:00Z",
            "2027-02-29T00:00:00Z", "2026-02-30T00:00:00Z", "2026-04-31T00:00:00Z", "2026-00-10T00:00:00Z", "2026-13-10T00:00:00Z",
            "2026-12-00T00:00:00Z", "2026-12-22T24:00:00Z", "2026-12-22T12:60:00Z", "2026-12-22T12:00:61Z", "é026-12-22T12:00:00Z", "abcd-ef-ghTij:kl:mnZ",
        ] {
            assert_eq!(parse_time(bad), None, "{bad:?}");
        }
        assert_eq!(parse_time("2100-02-29T00:00:00Z"), None, "2100 is not a leap year");
        assert!(parse_time("2000-02-29T00:00:00Z").is_some(), "2000 is");
    }

    use super::parse_time;

    #[test]
    fn times_parse_to_seconds() {
        assert_eq!(parse_time("1970-01-01T00:00:00Z"), Some(0));
        assert_eq!(parse_time("2000-03-01T00:00:00Z"), Some(951_868_800));
        assert_eq!(parse_time("2026-12-22T12:00:00Z"), Some(1_797_940_800));
        assert_eq!(parse_time("2026-12-22 12:00:00"), None);
        assert_eq!(parse_time("2026-13-22T12:00:00Z"), None);
    }
}
