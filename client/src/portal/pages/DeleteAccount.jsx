import React from "react";

export default function DeleteAccount() {
  return (
    <div
      style={{
        minHeight: "100vh",
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        padding: "24px",
      }}
    >
      <div
        style={{
          width: "100%",
          maxWidth: "440px",
          padding: "32px",
          borderRadius: "20px",
          background: "rgba(15, 23, 42, 0.85)",
          border: "1px solid rgba(255,255,255,0.12)",
          textAlign: "center",
        }}
      >
        <h1 style={{ fontSize: "28px", marginBottom: "16px" }}>
          Delete Your Account
        </h1>

        <p style={{ color: "#94a3b8", lineHeight: 1.6 }}>
          Permanently delete your Mom's Computer account
          and associated personal data.
        </p>
      </div>
    </div>
  );
}