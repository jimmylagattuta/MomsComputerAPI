import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";

import {
  fetchSupportMessages,
  fetchSupportThread,
  fetchSupportThreads,
  sendSupportMessage,
} from "../services/textMomApi";

const MAX_IMAGES = 4;

function formatThreadTime(value) {
  if (!value) return "";

  const date = new Date(value);

  if (Number.isNaN(date.getTime())) return "";

  return date.toLocaleString([], {
    month: "short",
    day: "numeric",
    hour: "numeric",
    minute: "2-digit",
  });
}

function formatMessageTime(value) {
  if (!value) return "";

  const date = new Date(value);

  if (Number.isNaN(date.getTime())) return "";

  return date.toLocaleTimeString([], {
    hour: "numeric",
    minute: "2-digit",
  });
}

function getDisplayName(thread) {
  const snap = thread?.support_identity_snapshot || {};

  return (
    snap.name ||
    [snap.first_name, snap.last_name].filter(Boolean).join(" ").trim() ||
    snap.email ||
    snap.phone ||
    (thread?.id ? `User #${thread.id}` : "Support thread")
  );
}

function getSubline(thread) {
  const snap = thread?.support_identity_snapshot || {};
  return snap.email || snap.phone || "Support user";
}

function mergeMessagesById(messages) {
  const map = new Map();

  messages.forEach((message) => {
    if (message?.id == null) return;
    map.set(message.id, message);
  });

  return [...map.values()].sort((a, b) => {
    const aTime = new Date(a?.created_at || 0).getTime();
    const bTime = new Date(b?.created_at || 0).getTime();

    if (aTime !== bTime) return aTime - bTime;
    return Number(a?.id || 0) - Number(b?.id || 0);
  });
}

export default function TextMomPanel() {
  const [threads, setThreads] = useState([]);
  const [threadsLoading, setThreadsLoading] = useState(true);
  const [threadsRefreshing, setThreadsRefreshing] = useState(false);
  const [threadsError, setThreadsError] = useState("");

  const [selectedThread, setSelectedThread] = useState(null);
  const [messages, setMessages] = useState([]);
  const [threadLoading, setThreadLoading] = useState(false);
  const [threadError, setThreadError] = useState("");

  const [draft, setDraft] = useState("");
  const [pickedFiles, setPickedFiles] = useState([]);
  const [sending, setSending] = useState(false);

  const fileInputRef = useRef(null);
  const messagesContainerRef = useRef(null);
  const lastMessageIdRef = useRef(null);

  const unreadCount = useMemo(
    () => threads.filter((thread) => thread?.support_unread).length,
    [threads]
  );

  const scrollToBottom = useCallback((behavior = "smooth") => {
    window.requestAnimationFrame(() => {
      window.requestAnimationFrame(() => {
        const container = messagesContainerRef.current;

        if (!container) return;

        container.scrollTo({
          top: container.scrollHeight,
          behavior,
        });
      });
    });
  }, []);

  const loadThreads = useCallback(async ({ silent = false } = {}) => {
    try {
      if (!silent) {
        setThreadsLoading(true);
      } else {
        setThreadsRefreshing(true);
      }

      setThreadsError("");

      const rows = await fetchSupportThreads();
      setThreads(rows);

      setSelectedThread((current) => {
        if (!current?.id) return current;

        const updated = rows.find((row) => row.id === current.id);
        return updated || current;
      });
    } catch (error) {
      console.error("[Text Mom Portal] thread load failed:", error);
      setThreadsError(error?.message || "Unable to load support threads.");
    } finally {
      setThreadsLoading(false);
      setThreadsRefreshing(false);
    }
  }, []);

  const loadThread = useCallback(
    async (threadId, { silent = false } = {}) => {
      try {
        if (!silent) {
          setThreadLoading(true);
        }

        setThreadError("");

        const [thread, rows] = await Promise.all([
          fetchSupportThread(threadId),
          fetchSupportMessages(threadId),
        ]);

        if (thread) {
          setSelectedThread(thread);
          setThreads((current) =>
            current.map((row) =>
              row.id === thread.id ? { ...row, ...thread, support_unread: false } : row
            )
          );
        }

        setMessages(mergeMessagesById(rows));
      } catch (error) {
        console.error("[Text Mom Portal] thread load failed:", error);
        setThreadError(error?.message || "Unable to load this support thread.");
      } finally {
        if (!silent) {
          setThreadLoading(false);
        }
      }
    },
    []
  );

  useEffect(() => {
    void loadThreads();
  }, [loadThreads]);

  useEffect(() => {
    if (!selectedThread?.id) return undefined;

    const intervalId = window.setInterval(() => {
      void loadThread(selectedThread.id, { silent: true });
      void loadThreads({ silent: true });
    }, 15000);

    return () => window.clearInterval(intervalId);
  }, [loadThread, loadThreads, selectedThread?.id]);

  useEffect(() => {
    if (messages.length === 0) {
      lastMessageIdRef.current = null;
      return;
    }

    const latestMessage = messages[messages.length - 1];
    const latestMessageId = latestMessage?.id ?? null;

    if (latestMessageId == null) return;

    if (lastMessageIdRef.current !== latestMessageId) {
      const isInitialThreadLoad = lastMessageIdRef.current == null;

      lastMessageIdRef.current = latestMessageId;
      scrollToBottom(isInitialThreadLoad ? "auto" : "smooth");
    }
  }, [messages, scrollToBottom]);

  const handleSelectThread = async (thread) => {
    if (!thread?.id) return;

    setSelectedThread({ ...thread, support_unread: false });
    lastMessageIdRef.current = null;
    setMessages([]);
    setDraft("");
    setPickedFiles([]);

    setThreads((current) =>
      current.map((row) =>
        row.id === thread.id ? { ...row, support_unread: false } : row
      )
    );

    await loadThread(thread.id);
  };

  const handleFileChange = (event) => {
    const incoming = Array.from(event.target.files || []);
    event.target.value = "";

    if (incoming.length === 0) return;

    setPickedFiles((current) => {
      const merged = [...current];

      incoming.forEach((file) => {
        const duplicate = merged.some(
          (existing) =>
            existing.name === file.name &&
            existing.size === file.size &&
            existing.lastModified === file.lastModified
        );

        if (!duplicate && merged.length < MAX_IMAGES) {
          merged.push(file);
        }
      });

      return merged.slice(0, MAX_IMAGES);
    });
  };

  const handleSend = async () => {
    const threadId = selectedThread?.id;
    const cleanBody = draft.trim();

    if (!threadId || sending || (!cleanBody && pickedFiles.length === 0)) {
      return;
    }

    const filesToSend = [...pickedFiles];

    try {
      setSending(true);
      setThreadError("");

      const created = await sendSupportMessage(
        threadId,
        cleanBody,
        filesToSend
      );

      setDraft("");
      setPickedFiles([]);

      if (created) {
        setMessages((current) =>
          mergeMessagesById([...current, created])
        );
      }

      await Promise.all([
        loadThread(threadId, { silent: true }),
        loadThreads({ silent: true }),
      ]);
    } catch (error) {
      console.error("[Text Mom Portal] send failed:", error);
      setThreadError(error?.message || "Unable to send reply.");
    } finally {
      setSending(false);
    }
  };

  const handleComposerKeyDown = (event) => {
    if (event.key !== "Enter" || event.shiftKey) return;

    event.preventDefault();
    void handleSend();
  };

  return (
    <section style={shellStyle}>
      <div style={heroStyle}>
        <div>
          <div style={eyebrowStyle}>Live Support</div>
          <h2 style={heroTitleStyle}>Text Mom Support Inbox</h2>
          <p style={heroBodyStyle}>
            Review user conversations and reply from the same support threads used
            by the mobile app.
          </p>
        </div>

        <div style={heroStatsStyle}>
          <StatChip label="Open threads" value={threads.length} />
          <StatChip label="Unread" value={unreadCount} accent />
          <button
            type="button"
            onClick={() => void loadThreads({ silent: true })}
            disabled={threadsRefreshing}
            style={{
              ...refreshButtonStyle,
              opacity: threadsRefreshing ? 0.6 : 1,
            }}
          >
            {threadsRefreshing ? "Refreshing..." : "Refresh"}
          </button>
        </div>
      </div>

      {threadsError ? (
        <div style={errorBannerStyle}>
          <div>
            <strong>Couldn&apos;t load the Text Mom inbox.</strong>
            <div style={errorDetailStyle}>{threadsError}</div>
          </div>

          <button
            type="button"
            onClick={() => void loadThreads()}
            style={errorRetryStyle}
          >
            Try again
          </button>
        </div>
      ) : null}

      <div className="text-mom-portal-grid" style={gridStyle}>
        <aside style={inboxStyle}>
          <div style={panelHeaderStyle}>
            <div>
              <div style={panelEyebrowStyle}>Inbox</div>
              <div style={panelTitleStyle}>Conversations</div>
            </div>

            <div style={countBadgeStyle}>{threads.length}</div>
          </div>

          <div style={threadListStyle}>
            {threadsLoading ? (
              <div style={emptyStateStyle}>Loading support threads...</div>
            ) : threads.length === 0 ? (
              <div style={emptyStateStyle}>
                No support threads yet. New Text Mom conversations will appear
                here.
              </div>
            ) : (
              threads.map((thread) => {
                const selected = selectedThread?.id === thread.id;
                const unread = Boolean(thread.support_unread);

                return (
                  <button
                    type="button"
                    key={thread.id}
                    onClick={() => void handleSelectThread(thread)}
                    style={{
                      ...threadButtonStyle,
                      ...(selected ? selectedThreadStyle : {}),
                      ...(unread ? unreadThreadStyle : {}),
                    }}
                  >
                    <div style={threadTopRowStyle}>
                      <div style={threadIdentityStyle}>
                        <div style={threadNameStyle}>
                          {getDisplayName(thread)}
                        </div>
                        <div style={threadSublineStyle}>
                          {getSubline(thread)}
                        </div>
                      </div>

                      <div style={threadMetaStyle}>
                        {thread.last_message_at ? (
                          <span>{formatThreadTime(thread.last_message_at)}</span>
                        ) : null}

                        {unread ? <span style={unreadDotStyle} /> : null}
                      </div>
                    </div>

                    <div style={threadFooterStyle}>
                      <span style={statusPillStyle}>
                        {thread.status || "open"}
                      </span>

                      <span style={assignedStyle}>
                        {thread.assigned_agent_name
                          ? `Assigned: ${thread.assigned_agent_name}`
                          : "Unassigned"}
                      </span>
                    </div>
                  </button>
                );
              })
            )}
          </div>
        </aside>

        <div style={conversationStyle}>
          {!selectedThread ? (
            <div style={conversationEmptyStyle}>
              <div style={conversationEmptyIconStyle}>💬</div>
              <h3 style={conversationEmptyTitleStyle}>
                Select a Text Mom conversation
              </h3>
              <p style={conversationEmptyBodyStyle}>
                Choose a user from the inbox to view the full thread and reply.
              </p>
            </div>
          ) : (
            <>
              <div style={conversationHeaderStyle}>
                <div style={{ minWidth: 0 }}>
                  <div style={liveBadgeStyle}>
                    <span style={liveDotStyle} />
                    Text Mom thread
                  </div>

                  <h3 style={conversationTitleStyle}>
                    {getDisplayName(selectedThread)}
                  </h3>

                  <div style={conversationSubtitleStyle}>
                    {getSubline(selectedThread)}
                    {selectedThread.assigned_agent_name
                      ? ` • Assigned to ${selectedThread.assigned_agent_name}`
                      : " • Unassigned"}
                  </div>
                </div>

                <button
                  type="button"
                  onClick={() =>
                    void loadThread(selectedThread.id, { silent: true })
                  }
                  style={smallRefreshButtonStyle}
                >
                  Refresh thread
                </button>
              </div>

              {threadError ? (
                <div style={threadErrorStyle}>{threadError}</div>
              ) : null}

              <div ref={messagesContainerRef} style={messagesStyle}>
                {threadLoading ? (
                  <div style={messageLoadingStyle}>Opening conversation...</div>
                ) : messages.length === 0 ? (
                  <div style={messageLoadingStyle}>
                    No messages are available in this thread yet.
                  </div>
                ) : (
                  messages.map((message) => (
                    <MessageBubble key={message.id} message={message} />
                  ))
                )}

              </div>

              {pickedFiles.length > 0 ? (
                <div style={attachmentsStyle}>
                  <div style={attachmentsTitleStyle}>
                    Attachments ({pickedFiles.length}/{MAX_IMAGES})
                  </div>

                  <div style={attachmentListStyle}>
                    {pickedFiles.map((file, index) => (
                      <div
                        key={`${file.name}-${file.size}-${index}`}
                        style={attachmentChipStyle}
                      >
                        <span style={attachmentNameStyle}>{file.name}</span>

                        <button
                          type="button"
                          onClick={() =>
                            setPickedFiles((current) =>
                              current.filter((_, itemIndex) => itemIndex !== index)
                            )
                          }
                          style={removeAttachmentStyle}
                          aria-label={`Remove ${file.name}`}
                        >
                          ×
                        </button>
                      </div>
                    ))}
                  </div>
                </div>
              ) : null}

              <div style={composerStyle}>
                <input
                  ref={fileInputRef}
                  type="file"
                  accept="image/*"
                  multiple
                  onChange={handleFileChange}
                  style={{ display: "none" }}
                />

                <button
                  type="button"
                  onClick={() => fileInputRef.current?.click()}
                  disabled={sending || pickedFiles.length >= MAX_IMAGES}
                  style={attachButtonStyle}
                  title="Attach images"
                >
                  📎
                </button>

                <textarea
                  value={draft}
                  onChange={(event) => setDraft(event.target.value)}
                  onKeyDown={handleComposerKeyDown}
                  placeholder="Reply as support..."
                  rows={2}
                  style={composerInputStyle}
                  disabled={sending}
                />

                <button
                  type="button"
                  onClick={() => void handleSend()}
                  disabled={
                    sending || (!draft.trim() && pickedFiles.length === 0)
                  }
                  style={{
                    ...sendButtonStyle,
                    opacity:
                      sending || (!draft.trim() && pickedFiles.length === 0)
                        ? 0.5
                        : 1,
                  }}
                >
                  {sending ? "Sending..." : "Send"}
                </button>
              </div>

              <div style={composerHintStyle}>
                Enter sends • Shift + Enter adds a new line • Up to 4 images
              </div>
            </>
          )}
        </div>
      </div>

      <style>
        {`
          @media (max-width: 900px) {
            .text-mom-portal-grid {
              grid-template-columns: 1fr !important;
              height: auto !important;
              min-height: 0 !important;
              max-height: none !important;
            }
          }
        `}
      </style>
    </section>
  );
}

function StatChip({ label, value, accent = false }) {
  return (
    <div
      style={{
        ...statChipStyle,
        ...(accent ? statChipAccentStyle : {}),
      }}
    >
      <span style={statChipLabelStyle}>{label}</span>
      <strong style={statChipValueStyle}>{value}</strong>
    </div>
  );
}

function MessageBubble({ message }) {
  const mine = message?.direction === "inbound_from_support";
  const system = message?.direction === "system";

  return (
    <div
      style={{
        ...messageRowStyle,
        justifyContent: system ? "center" : mine ? "flex-end" : "flex-start",
      }}
    >
      <div
        style={{
          ...messageBubbleStyle,
          ...(system
            ? messageSystemStyle
            : mine
              ? messageMineStyle
              : messageTheirsStyle),
        }}
      >
        {system ? <div style={systemLabelStyle}>System</div> : null}

        {message?.body ? (
          <div style={messageBodyStyle}>{message.body}</div>
        ) : null}

        {Array.isArray(message?.images) && message.images.length > 0 ? (
          <div style={messageImagesStyle}>
            {message.images.map((image, index) => (
              <a
                key={`${message.id}-${image.id || index}`}
                href={image.url}
                target="_blank"
                rel="noreferrer"
                style={imageLinkStyle}
              >
                <img
                  src={image.url}
                  alt={image.filename || "Support attachment"}
                  style={messageImageStyle}
                />
              </a>
            ))}
          </div>
        ) : null}

        <div
          style={{
            ...messageMetaStyle,
            color: mine ? "rgba(255,255,255,0.72)" : "#94a3b8",
          }}
        >
          {system
            ? "System"
            : mine
              ? message.author_agent_name || "Support"
              : "User"}
          {message?.created_at
            ? ` • ${formatMessageTime(message.created_at)}`
            : ""}
        </div>
      </div>
    </div>
  );
}

const shellStyle = {
  display: "grid",
  gap: 18,
  padding: "0 0 28px",
};

const heroStyle = {
  display: "flex",
  flexWrap: "wrap",
  alignItems: "center",
  justifyContent: "space-between",
  gap: 18,
  padding: "22px",
  borderRadius: 24,
  background:
    "radial-gradient(circle at top left, rgba(34,211,238,0.18), transparent 36%), radial-gradient(circle at bottom right, rgba(168,85,247,0.18), transparent 38%), rgba(15,23,42,0.84)",
  border: "1px solid rgba(103,232,249,0.22)",
  boxShadow: "0 22px 60px rgba(0,0,0,0.26)",
};

const eyebrowStyle = {
  color: "#67e8f9",
  fontSize: "0.72rem",
  fontWeight: 950,
  letterSpacing: "0.12em",
  textTransform: "uppercase",
};

const heroTitleStyle = {
  margin: "6px 0 6px",
  fontSize: "1.65rem",
  lineHeight: 1.1,
  color: "#ffffff",
};

const heroBodyStyle = {
  margin: 0,
  maxWidth: 650,
  color: "#cbd5e1",
  lineHeight: 1.55,
};

const heroStatsStyle = {
  display: "flex",
  alignItems: "stretch",
  gap: 10,
  flexWrap: "wrap",
};

const statChipStyle = {
  minWidth: 104,
  padding: "10px 13px",
  borderRadius: 16,
  background: "rgba(255,255,255,0.05)",
  border: "1px solid rgba(255,255,255,0.09)",
  display: "grid",
  gap: 3,
};

const statChipAccentStyle = {
  background: "rgba(59,130,246,0.14)",
  border: "1px solid rgba(96,165,250,0.28)",
};

const statChipLabelStyle = {
  color: "#94a3b8",
  fontSize: "0.72rem",
  fontWeight: 800,
};

const statChipValueStyle = {
  color: "#ffffff",
  fontSize: "1.2rem",
};

const refreshButtonStyle = {
  border: "1px solid rgba(103,232,249,0.30)",
  borderRadius: 15,
  padding: "10px 14px",
  background: "rgba(34,211,238,0.10)",
  color: "#a5f3fc",
  fontWeight: 900,
  cursor: "pointer",
};

const errorBannerStyle = {
  display: "flex",
  alignItems: "center",
  justifyContent: "space-between",
  gap: 14,
  padding: "14px 16px",
  borderRadius: 18,
  background: "rgba(239,68,68,0.11)",
  border: "1px solid rgba(248,113,113,0.28)",
  color: "#fecaca",
};

const errorDetailStyle = {
  marginTop: 4,
  color: "#fca5a5",
  fontSize: "0.86rem",
};

const errorRetryStyle = {
  border: "1px solid rgba(248,113,113,0.30)",
  borderRadius: 12,
  padding: "8px 12px",
  background: "rgba(255,255,255,0.04)",
  color: "#ffffff",
  fontWeight: 900,
  cursor: "pointer",
};

const gridStyle = {
  display: "grid",
  gridTemplateColumns: "minmax(290px, 380px) minmax(0, 1fr)",
  height: "min(760px, calc(100vh - 180px))",
  minHeight: 620,
  borderRadius: 24,
  overflow: "hidden",
  border: "1px solid rgba(255,255,255,0.10)",
  background: "rgba(2,6,23,0.50)",
  boxShadow: "0 26px 70px rgba(0,0,0,0.32)",
};

const inboxStyle = {
  minWidth: 0,
  minHeight: 0,
  overflow: "hidden",
  display: "flex",
  flexDirection: "column",
  background: "rgba(15,23,42,0.82)",
  borderRight: "1px solid rgba(255,255,255,0.08)",
};

const panelHeaderStyle = {
  minHeight: 76,
  padding: "16px",
  display: "flex",
  alignItems: "center",
  justifyContent: "space-between",
  gap: 12,
  borderBottom: "1px solid rgba(255,255,255,0.08)",
};

const panelEyebrowStyle = {
  color: "#67e8f9",
  fontSize: "0.68rem",
  fontWeight: 950,
  textTransform: "uppercase",
  letterSpacing: "0.1em",
};

const panelTitleStyle = {
  marginTop: 3,
  color: "#ffffff",
  fontSize: "1.05rem",
  fontWeight: 950,
};

const countBadgeStyle = {
  minWidth: 34,
  height: 34,
  borderRadius: 999,
  display: "grid",
  placeItems: "center",
  padding: "0 9px",
  background: "rgba(59,130,246,0.18)",
  border: "1px solid rgba(96,165,250,0.28)",
  color: "#bfdbfe",
  fontWeight: 950,
};

const threadListStyle = {
  flex: 1,
  minHeight: 0,
  overflowY: "auto",
  padding: 10,
  display: "grid",
  alignContent: "start",
  gap: 8,
};

const emptyStateStyle = {
  padding: "24px 16px",
  color: "#94a3b8",
  textAlign: "center",
  lineHeight: 1.55,
};

const threadButtonStyle = {
  width: "100%",
  borderRadius: 16,
  border: "1px solid rgba(255,255,255,0.07)",
  background: "rgba(255,255,255,0.035)",
  padding: 13,
  color: "#ffffff",
  textAlign: "left",
  cursor: "pointer",
};

const selectedThreadStyle = {
  background:
    "linear-gradient(135deg, rgba(34,211,238,0.13), rgba(59,130,246,0.13))",
  border: "1px solid rgba(103,232,249,0.32)",
  boxShadow: "0 12px 26px rgba(2,132,199,0.10)",
};

const unreadThreadStyle = {
  border: "1px solid rgba(96,165,250,0.32)",
};

const threadTopRowStyle = {
  display: "flex",
  justifyContent: "space-between",
  alignItems: "flex-start",
  gap: 10,
};

const threadIdentityStyle = {
  minWidth: 0,
  flex: 1,
};

const threadNameStyle = {
  fontWeight: 950,
  overflow: "hidden",
  whiteSpace: "nowrap",
  textOverflow: "ellipsis",
};

const threadSublineStyle = {
  marginTop: 4,
  color: "#94a3b8",
  fontSize: "0.78rem",
  overflow: "hidden",
  whiteSpace: "nowrap",
  textOverflow: "ellipsis",
};

const threadMetaStyle = {
  display: "flex",
  alignItems: "center",
  gap: 7,
  color: "#64748b",
  fontSize: "0.68rem",
  whiteSpace: "nowrap",
};

const unreadDotStyle = {
  width: 9,
  height: 9,
  borderRadius: "50%",
  background: "#60a5fa",
  boxShadow: "0 0 12px rgba(96,165,250,0.72)",
};

const threadFooterStyle = {
  marginTop: 10,
  display: "flex",
  alignItems: "center",
  justifyContent: "space-between",
  gap: 8,
};

const statusPillStyle = {
  padding: "4px 8px",
  borderRadius: 999,
  background: "rgba(34,197,94,0.09)",
  border: "1px solid rgba(74,222,128,0.18)",
  color: "#86efac",
  fontSize: "0.68rem",
  fontWeight: 900,
  textTransform: "capitalize",
};

const assignedStyle = {
  minWidth: 0,
  overflow: "hidden",
  textOverflow: "ellipsis",
  whiteSpace: "nowrap",
  color: "#64748b",
  fontSize: "0.68rem",
};

const conversationStyle = {
  minWidth: 0,
  minHeight: 0,
  overflow: "hidden",
  display: "flex",
  flexDirection: "column",
  background:
    "radial-gradient(circle at top right, rgba(168,85,247,0.08), transparent 34%), rgba(8,18,37,0.86)",
};

const conversationEmptyStyle = {
  flex: 1,
  minHeight: 520,
  display: "grid",
  placeItems: "center",
  alignContent: "center",
  padding: 28,
  textAlign: "center",
};

const conversationEmptyIconStyle = {
  width: 72,
  height: 72,
  borderRadius: 22,
  display: "grid",
  placeItems: "center",
  marginBottom: 16,
  fontSize: "2rem",
  background: "rgba(59,130,246,0.10)",
  border: "1px solid rgba(96,165,250,0.18)",
};

const conversationEmptyTitleStyle = {
  margin: 0,
  color: "#ffffff",
  fontSize: "1.25rem",
};

const conversationEmptyBodyStyle = {
  margin: "8px 0 0",
  maxWidth: 420,
  color: "#94a3b8",
  lineHeight: 1.55,
};

const conversationHeaderStyle = {
  minHeight: 82,
  display: "flex",
  alignItems: "center",
  justifyContent: "space-between",
  gap: 14,
  padding: "14px 18px",
  borderBottom: "1px solid rgba(255,255,255,0.08)",
};

const liveBadgeStyle = {
  display: "inline-flex",
  alignItems: "center",
  gap: 7,
  color: "#a5f3fc",
  fontSize: "0.68rem",
  fontWeight: 950,
  textTransform: "uppercase",
  letterSpacing: "0.08em",
};

const liveDotStyle = {
  width: 8,
  height: 8,
  borderRadius: "50%",
  background: "#22c55e",
  boxShadow: "0 0 12px rgba(34,197,94,0.72)",
};

const conversationTitleStyle = {
  margin: "4px 0 2px",
  color: "#ffffff",
  fontSize: "1.1rem",
  overflow: "hidden",
  whiteSpace: "nowrap",
  textOverflow: "ellipsis",
};

const conversationSubtitleStyle = {
  color: "#94a3b8",
  fontSize: "0.78rem",
  overflow: "hidden",
  whiteSpace: "nowrap",
  textOverflow: "ellipsis",
};

const smallRefreshButtonStyle = {
  border: "1px solid rgba(255,255,255,0.10)",
  borderRadius: 12,
  padding: "8px 11px",
  background: "rgba(255,255,255,0.04)",
  color: "#cbd5e1",
  fontWeight: 800,
  cursor: "pointer",
};

const threadErrorStyle = {
  margin: "12px 14px 0",
  padding: "10px 12px",
  borderRadius: 12,
  background: "rgba(239,68,68,0.11)",
  border: "1px solid rgba(248,113,113,0.22)",
  color: "#fecaca",
  fontSize: "0.84rem",
};

const messagesStyle = {
  flex: "1 1 auto",
  minHeight: 0,
  overflowY: "auto",
  padding: "20px 18px",
};

const messageLoadingStyle = {
  minHeight: 320,
  display: "grid",
  placeItems: "center",
  color: "#94a3b8",
};

const messageRowStyle = {
  width: "100%",
  display: "flex",
  marginBottom: 12,
};

const messageBubbleStyle = {
  maxWidth: "min(72%, 720px)",
  borderRadius: 18,
  padding: "11px 13px 9px",
  boxShadow: "0 12px 28px rgba(0,0,0,0.16)",
};

const messageMineStyle = {
  background:
    "linear-gradient(135deg, rgba(37,99,235,0.98), rgba(79,70,229,0.96))",
  border: "1px solid rgba(147,197,253,0.24)",
  color: "#ffffff",
  borderBottomRightRadius: 6,
};

const messageTheirsStyle = {
  background: "rgba(255,255,255,0.07)",
  border: "1px solid rgba(255,255,255,0.10)",
  color: "#f8fafc",
  borderBottomLeftRadius: 6,
};

const messageSystemStyle = {
  maxWidth: "80%",
  background: "rgba(59,130,246,0.08)",
  border: "1px solid rgba(96,165,250,0.18)",
  color: "#dbeafe",
  textAlign: "center",
};

const systemLabelStyle = {
  marginBottom: 5,
  color: "#93c5fd",
  fontSize: "0.68rem",
  fontWeight: 950,
  textTransform: "uppercase",
  letterSpacing: "0.08em",
};

const messageBodyStyle = {
  whiteSpace: "pre-wrap",
  overflowWrap: "anywhere",
  lineHeight: 1.45,
};

const messageImagesStyle = {
  display: "grid",
  gridTemplateColumns: "repeat(2, minmax(0, 1fr))",
  gap: 8,
  marginTop: 9,
};

const imageLinkStyle = {
  display: "block",
  borderRadius: 12,
  overflow: "hidden",
  background: "rgba(2,6,23,0.22)",
};

const messageImageStyle = {
  width: "100%",
  height: 180,
  objectFit: "cover",
  display: "block",
};

const messageMetaStyle = {
  marginTop: 6,
  fontSize: "0.66rem",
  fontWeight: 700,
};

const attachmentsStyle = {
  padding: "10px 14px",
  borderTop: "1px solid rgba(255,255,255,0.07)",
  background: "rgba(2,6,23,0.20)",
};

const attachmentsTitleStyle = {
  color: "#94a3b8",
  fontSize: "0.7rem",
  fontWeight: 900,
  marginBottom: 7,
};

const attachmentListStyle = {
  display: "flex",
  gap: 7,
  flexWrap: "wrap",
};

const attachmentChipStyle = {
  display: "flex",
  alignItems: "center",
  gap: 7,
  maxWidth: 240,
  padding: "6px 8px 6px 10px",
  borderRadius: 10,
  background: "rgba(255,255,255,0.05)",
  border: "1px solid rgba(255,255,255,0.08)",
};

const attachmentNameStyle = {
  minWidth: 0,
  overflow: "hidden",
  textOverflow: "ellipsis",
  whiteSpace: "nowrap",
  color: "#cbd5e1",
  fontSize: "0.72rem",
};

const removeAttachmentStyle = {
  width: 22,
  height: 22,
  borderRadius: 999,
  border: "none",
  background: "rgba(239,68,68,0.16)",
  color: "#fecaca",
  cursor: "pointer",
};

const composerStyle = {
  display: "grid",
  gridTemplateColumns: "44px minmax(0, 1fr) auto",
  gap: 9,
  alignItems: "end",
  padding: "12px 14px",
  borderTop: "1px solid rgba(255,255,255,0.08)",
  background: "rgba(2,6,23,0.42)",
};

const attachButtonStyle = {
  width: 44,
  height: 44,
  borderRadius: 13,
  border: "1px solid rgba(103,232,249,0.18)",
  background: "rgba(34,211,238,0.08)",
  color: "#a5f3fc",
  cursor: "pointer",
  fontSize: "1rem",
};

const composerInputStyle = {
  width: "100%",
  minHeight: 44,
  maxHeight: 140,
  resize: "vertical",
  boxSizing: "border-box",
  borderRadius: 14,
  padding: "11px 12px",
  border: "1px solid rgba(255,255,255,0.11)",
  background: "rgba(255,255,255,0.055)",
  color: "#ffffff",
  outline: "none",
  font: "inherit",
  lineHeight: 1.4,
};

const sendButtonStyle = {
  minHeight: 44,
  borderRadius: 13,
  padding: "0 16px",
  border: "1px solid rgba(103,232,249,0.24)",
  background:
    "linear-gradient(135deg, rgba(34,211,238,0.88), rgba(59,130,246,0.92))",
  color: "#06111f",
  fontWeight: 950,
  cursor: "pointer",
};

const composerHintStyle = {
  padding: "0 14px 11px",
  background: "rgba(2,6,23,0.42)",
  color: "#64748b",
  fontSize: "0.68rem",
};