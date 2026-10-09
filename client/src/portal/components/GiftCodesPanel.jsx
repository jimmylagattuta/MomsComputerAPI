import React, { useCallback, useEffect, useState } from "react";

const API = "/v1/admin/gift_codes";
const durations = [
  { label: "5 minutes (testing)", value: "5_minutes" },
  { label: "1 month", value: "1_month" },
  { label: "3 months", value: "3_months" },
  { label: "6 months", value: "6_months" },
  { label: "11 months", value: "11_months" },
  { label: "12 months", value: "12_months" },
];
const surface = { background: "rgba(20,30,52,.92)", border: "1px solid rgba(148,163,184,.2)", borderRadius: 18, padding: 22 };
const inputStyle = { width: "100%", padding: "12px", borderRadius: 10, border: "1px solid #52627a", background: "#0f172a", color: "white", boxSizing: "border-box" };
const buttonStyle = { border: "1px solid #4576aa", borderRadius: 10, padding: "11px 15px", background: "#24466e", color: "white", fontWeight: 800, cursor: "pointer" };

async function apiRequest(path = "", options = {}) {
  const token = localStorage.getItem("portalToken");
  if (!token) throw new Error("Your admin session has expired. Please sign in again.");
  const response = await fetch(`${API}${path}`, {
    ...options,
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${token}`,
      ...options.headers,
    },
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(data.error || data.message || `Request failed (${response.status})`);
  return data;
}

function dateText(value) {
  if (!value) return "—";
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? "—" : date.toLocaleString();
}

export default function GiftCodesPanel() {
  const [duration, setDuration] = useState("12_months");
  const [quantity, setQuantity] = useState(1);
  const [codes, setCodes] = useState([]);
  const [created, setCreated] = useState([]);
  const [loading, setLoading] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");

  const refresh = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      const data = await apiRequest();
      setCodes(Array.isArray(data) ? data : Array.isArray(data.gift_codes) ? data.gift_codes : []);
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => { refresh(); }, [refresh]);

  async function generate(event) {
    event.preventDefault();
    const count = Number(quantity);
    if (!Number.isInteger(count) || count < 1 || count > 100) {
      setError("Quantity must be between 1 and 100.");
      return;
    }
    setSubmitting(true);
    setError("");
    setMessage("");
    setCreated([]);
    try {
      const data = await apiRequest("", {
        method: "POST",
        body: JSON.stringify({ duration, quantity: count }),
      });
      const generated = Array.isArray(data.gift_codes) ? data.gift_codes : [];
      setCreated(generated);
      setMessage(`${generated.length} gift code(s) generated.`);
      await refresh();
    } catch (err) {
      setError(err.message);
    } finally {
      setSubmitting(false);
    }
  }

  async function revoke(item) {
    if (!window.confirm(`Revoke unused code ${item.code}? This cannot be undone.`)) return;
    setError("");
    setMessage("");
    try {
      await apiRequest(`/${encodeURIComponent(item.id)}/revoke`, { method: "POST" });
      setMessage("Code revoked.");
      await refresh();
    } catch (err) {
      setError(err.message);
    }
  }

  async function copy(value) {
    try {
      await navigator.clipboard.writeText(value);
      setMessage("Copied to clipboard.");
    } catch {
      setError("Copy failed. Select and copy the code manually.");
    }
  }

  const status = (item) => item.revoked_at ? "Revoked" : item.redeemed_at ? "Redeemed" : "Available";

  return (
    <section style={{ display: "grid", gap: 20, color: "#f8fafc" }}>
      <div style={surface}>
        <h2 style={{ marginTop: 0 }}>🎁 Gift Code Manager</h2>
        <p style={{ color: "#aebed3" }}>Generate single-use Premium codes for reporters, families, and promotional gifts.</p>
        <form onSubmit={generate} style={{ display: "grid", gap: 14, maxWidth: 540 }}>
          <label>Premium duration
            <select value={duration} onChange={(e) => setDuration(e.target.value)} style={{ ...inputStyle, marginTop: 6 }}>
              {durations.map((d) => <option key={d.value} value={d.value}>{d.label}</option>)}
            </select>
          </label>
          <label>Number of codes (1–100)
            <input type="number" min="1" max="100" step="1" value={quantity} onChange={(e) => setQuantity(e.target.value)} style={{ ...inputStyle, marginTop: 6 }} />
          </label>
          <button type="submit" disabled={submitting} style={{ ...buttonStyle, opacity: submitting ? .6 : 1 }}>
            {submitting ? "Generating…" : "Generate Gift Codes"}
          </button>
        </form>
        {error && <p role="alert" style={{ color: "#fca5a5" }}>{error}</p>}
        {message && <p role="status" style={{ color: "#86efac" }}>{message}</p>}
        {created.length > 0 && (
          <div style={{ marginTop: 20 }}>
            <h3>Newly generated codes</h3>
            <button type="button" style={buttonStyle} onClick={() => copy(created.map((item) => item.code).join("\n"))}>Copy all codes</button>
            <pre style={{ whiteSpace: "pre-wrap", overflowWrap: "anywhere", background: "#0b1222", padding: 14, borderRadius: 12 }}>{created.map((item) => item.code).join("\n")}</pre>
          </div>
        )}
      </div>
      <div style={surface}>
        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: 12 }}>
          <h3>Gift codes ({codes.length})</h3>
          <button type="button" onClick={refresh} disabled={loading} style={buttonStyle}>{loading ? "Loading…" : "Refresh"}</button>
        </div>
        <div style={{ overflowX: "auto" }}>
          <table style={{ width: "100%", borderCollapse: "collapse", textAlign: "left", minWidth: 650 }}>
            <thead><tr>{["Code", "Duration", "Status", "Redeemed at", "Expires at", "Action"].map((h) => <th key={h} style={{ padding: 12, borderBottom: "1px solid #334155" }}>{h}</th>)}</tr></thead>
            <tbody>
              {codes.map((item) => (
                <tr key={item.id}>
                  <td style={{ padding: 12 }}><code>{item.code}</code></td>
                  <td style={{ padding: 12 }}>{durations.find((d) => d.value === item.duration)?.label || item.duration}</td>
                  <td style={{ padding: 12 }}>{status(item)}</td>
                  <td style={{ padding: 12 }}>{dateText(item.redeemed_at)}</td>
                  <td style={{ padding: 12 }}>{dateText(item.expires_at)}</td>
                  <td style={{ padding: 12, whiteSpace: "nowrap" }}>
                    <button type="button" onClick={() => copy(item.code)} style={{ ...buttonStyle, marginRight: 6 }}>Copy</button>
                    {status(item) === "Available" && <button type="button" onClick={() => revoke(item)} style={{ ...buttonStyle, background: "#71343f" }}>Revoke</button>}
                  </td>
                </tr>
              ))}
              {!loading && codes.length === 0 && <tr><td colSpan={6} style={{ padding: 16, color: "#aebed3" }}>No gift codes found.</td></tr>}
            </tbody>
          </table>
        </div>
      </div>
    </section>
  );
}
