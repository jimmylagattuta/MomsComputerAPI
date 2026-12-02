
import React, { useState } from "react";

const LOGIN_URL = "/v1/auth/login";
const DELETE_URL = "/v1/me";

export default function DeleteAccount() {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [token, setToken] = useState(null);
  const [confirmedEmail, setConfirmedEmail] = useState("");

  const [showPassword, setShowPassword] = useState(false);
  const [showModal, setShowModal] = useState(false);
  const [isLoading, setIsLoading] = useState(false);
  const [isDeleting, setIsDeleting] = useState(false);
  const [isDeleted, setIsDeleted] = useState(false);
  const [error, setError] = useState("");

  const readJson = async (response) => {
    const text = await response.text();

    if (!text) return {};

    try {
      return JSON.parse(text);
    } catch {
      throw new Error("The server returned an unexpected response.");
    }
  };

  const handleLogin = async (event) => {
    event.preventDefault();

    if (isLoading) return;

    setError("");
    setToken(null);
    setIsLoading(true);

    try {
      const response = await fetch(LOGIN_URL, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Accept: "application/json",
        },
        body: JSON.stringify({
          user: {
            email: email.trim().toLowerCase(),
            password,
          },
        }),
      });

      const data = await readJson(response);

      if (!response.ok) {
        if (
          response.status === 401 ||
          data.error === "invalid_credentials"
        ) {
          throw new Error("Incorrect email or password.");
        }

        throw new Error(
          data.message || "Unable to verify your account."
        );
      }

      if (!data.token) {
        throw new Error("Authentication token was not returned.");
      }

      // Keep the token in component memory only.
      setToken(data.token);
      setConfirmedEmail(
        data.user?.email || email.trim().toLowerCase()
      );

      // Clear the password after authentication.
      setPassword("");
      setShowModal(true);
    } catch (err) {
      setError(
        err.message || "Something went wrong. Please try again."
      );
    } finally {
      setIsLoading(false);
    }
  };

  const cancelDeletion = () => {
    if (isDeleting) return;

    setShowModal(false);
    setToken(null);
    setConfirmedEmail("");
  };

  const handleDelete = async () => {
    if (!token || isDeleting) return;

    setError("");
    setIsDeleting(true);

    try {
      const response = await fetch(DELETE_URL, {
        method: "DELETE",
        headers: {
          Authorization: `Bearer ${token}`,
          Accept: "application/json",
        },
      });

      const data = await readJson(response);

      if (!response.ok || data.ok !== true) {
        throw new Error(
          data.message ||
            "Account deletion failed. Please try again."
        );
      }

      setIsDeleted(true);
      setShowModal(false);
      setToken(null);
      setPassword("");
      setEmail("");
      setConfirmedEmail("");
    } catch (err) {
      setError(
        err.message ||
          "Unable to delete your account. Please try again."
      );
      setShowModal(false);
      setToken(null);
      setConfirmedEmail("");
    } finally {
      setIsDeleting(false);
    }
  };

  const inputStyle = {
    width: "100%",
    padding: "15px 16px",
    borderRadius: "12px",
    border: "1px solid rgba(255,255,255,0.15)",
    background: "rgba(255,255,255,0.06)",
    color: "#ffffff",
    fontSize: "16px",
    boxSizing: "border-box",
    outline: "none",
  };

  const buttonStyle = {
    width: "100%",
    padding: "15px",
    border: "none",
    borderRadius: "12px",
    fontSize: "16px",
    fontWeight: 800,
    cursor: "pointer",
    background:
      "linear-gradient(135deg, #67e8f9, #a78bfa, #f472b6)",
    color: "#081120",
  };

  return (
    <div
      style={{
        minHeight: "100vh",
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        padding: "24px",
        boxSizing: "border-box",
      }}
    >
      <div
        style={{
          width: "100%",
          maxWidth: "440px",
          padding: "32px",
          borderRadius: "20px",
          background: "rgba(15,23,42,0.85)",
          border: "1px solid rgba(255,255,255,0.12)",
          textAlign: "center",
          boxSizing: "border-box",
        }}
      >
        {isDeleted ? (
          <>
            <h1 style={{ fontSize: "28px", marginBottom: "16px" }}>
              Account Deleted
            </h1>

            <p style={{ color: "#a7f3d0", lineHeight: 1.7 }}>
              Your Mom&apos;s Computer account deletion
              has been completed successfully.
            </p>

            <p style={{ color: "#94a3b8", fontSize: "14px" }}>
              Thank you for using Mom&apos;s Computer.
            </p>
          </>
        ) : (
          <>
            <h1 style={{ fontSize: "28px", marginBottom: "16px" }}>
              Delete Your Account
            </h1>

            <p
              style={{
                color: "#94a3b8",
                lineHeight: 1.6,
                marginBottom: "24px",
              }}
            >
              Enter your Mom&apos;s Computer account
              credentials to permanently deactivate
              your account.
            </p>

            <form
              onSubmit={handleLogin}
              style={{ display: "grid", gap: "14px" }}
            >
              <input
                type="email"
                placeholder="Email address"
                aria-label="Email address"
                autoComplete="email"
                required
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                disabled={isLoading}
                style={inputStyle}
              />

              <div style={{ position: "relative" }}>
                <input
                  type={showPassword ? "text" : "password"}
                  placeholder="Password"
                  aria-label="Password"
                  autoComplete="current-password"
                  required
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  disabled={isLoading}
                  style={{
                    ...inputStyle,
                    paddingRight: "85px",
                  }}
                />

                <button
                  type="button"
                  onClick={() => setShowPassword(!showPassword)}
                  aria-label={
                    showPassword ? "Hide password" : "Show password"
                  }
                  style={{
                    position: "absolute",
                    right: "12px",
                    top: "50%",
                    transform: "translateY(-50%)",
                    border: "none",
                    background: "transparent",
                    color: "#67e8f9",
                    cursor: "pointer",
                  }}
                >
                  {showPassword ? "Hide" : "Show"}
                </button>
              </div>

              {error && (
                <div
                  role="alert"
                  style={{
                    padding: "12px",
                    color: "#fecaca",
                    background: "rgba(239,68,68,0.14)",
                    borderRadius: "10px",
                    fontSize: "14px",
                  }}
                >
                  {error}
                </div>
              )}

              <button
                type="submit"
                disabled={isLoading || !email || !password}
                style={{
                  ...buttonStyle,
                  opacity: isLoading ? 0.65 : 1,
                }}
              >
                {isLoading
                  ? "Verifying Account..."
                  : "Continue to Account Deletion"}
              </button>
            </form>

            <p
              style={{
                color: "#94a3b8",
                fontSize: "13px",
                lineHeight: 1.7,
                marginTop: "24px",
              }}
            >
              This page is for deleting your Mom&apos;s
              Computer account, not your Google account.
              You will be asked to confirm before any
              deletion occurs.
            </p>
          </>
        )}
      </div>

      {showModal && (
        <div
          role="presentation"
          style={{
            position: "fixed",
            inset: 0,
            background: "rgba(0,0,0,0.78)",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            padding: "20px",
            zIndex: 1000,
          }}
        >
          <div
            role="dialog"
            aria-modal="true"
            aria-labelledby="delete-confirm-title"
            style={{
              width: "100%",
              maxWidth: "430px",
              padding: "30px",
              borderRadius: "20px",
              background: "#111827",
              border: "1px solid rgba(248,113,113,0.4)",
              boxShadow: "0 24px 80px rgba(0,0,0,0.6)",
              boxSizing: "border-box",
            }}
          >
            <h2
              id="delete-confirm-title"
              style={{
                color: "#fca5a5",
                fontSize: "24px",
                marginTop: 0,
              }}
            >
              Permanently Delete Account?
            </h2>

            <p style={{ color: "#cbd5e1", lineHeight: 1.7 }}>
              You are requesting deletion of:
            </p>

            <p
              style={{
                color: "#ffffff",
                fontWeight: 700,
                overflowWrap: "anywhere",
              }}
            >
              {confirmedEmail}
            </p>

            <p style={{ color: "#cbd5e1", lineHeight: 1.7 }}>
              Your account will be deactivated, your
              personal profile information anonymized,
              and your access permanently revoked.
              Some associated records may be retained
              under the current data-retention process.
            </p>

            <p
              style={{
                color: "#fcd34d",
                fontSize: "14px",
                lineHeight: 1.7,
              }}
            >
              Important: Deleting your account does not
              automatically cancel an active Apple App
              Store or Google Play subscription.
              Cancel subscriptions through the store
              where you purchased them.
            </p>

            <p style={{ color: "#fca5a5", fontWeight: 700 }}>
              This action cannot be undone.
            </p>

            <div style={{ display: "grid", gap: "12px" }}>
              <button
                type="button"
                onClick={handleDelete}
                disabled={isDeleting}
                style={{
                  ...buttonStyle,
                  background: "#dc2626",
                  color: "#ffffff",
                  opacity: isDeleting ? 0.65 : 1,
                }}
              >
                {isDeleting
                  ? "Deleting Account..."
                  : "Yes, Delete My Account"}
              </button>

              <button
                type="button"
                onClick={cancelDeletion}
                disabled={isDeleting}
                style={{
                  ...buttonStyle,
                  background: "rgba(255,255,255,0.08)",
                  color: "#ffffff",
                  border: "1px solid rgba(255,255,255,0.2)",
                }}
              >
                Cancel
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
