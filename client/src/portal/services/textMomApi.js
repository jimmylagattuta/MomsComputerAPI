const THREADS_URL = "/v1/support/text_threads";

function getPortalToken() {
  const token = localStorage.getItem("portalToken");

  if (!token) {
    throw new Error("Missing portal session.");
  }

  return token;
}

function handleUnauthorized(response) {
  if (response.status !== 401) return;

  localStorage.removeItem("portalToken");
  localStorage.removeItem("portalUser");

  window.location.href = "/portal/login";
}

async function parseResponse(response) {
  const text = await response.text();

  if (!text) {
    return null;
  }

  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

async function requestJson(url, options = {}) {
  const token = getPortalToken();

  const response = await fetch(url, {
    ...options,
    headers: {
      Accept: "application/json",
      ...(options.body instanceof FormData
        ? {}
        : { "Content-Type": "application/json" }),
      Authorization: `Bearer ${token}`,
      ...(options.headers || {}),
    },
  });

  handleUnauthorized(response);

  const data = await parseResponse(response);

  if (!response.ok) {
    throw new Error(
      data?.message ||
        data?.error ||
        `Request failed (${response.status}).`
    );
  }

  return data;
}

export async function fetchSupportThreads() {
  const data = await requestJson(THREADS_URL, {
    method: "GET",
  });

  return Array.isArray(data?.threads) ? data.threads : [];
}

export async function fetchSupportThread(threadId) {
  const data = await requestJson(`${THREADS_URL}/${threadId}`, {
    method: "GET",
  });

  return data?.thread || null;
}

export async function fetchSupportMessages(threadId) {
  const data = await requestJson(`${THREADS_URL}/${threadId}/messages`, {
    method: "GET",
  });

  return Array.isArray(data?.messages) ? data.messages : [];
}

export async function sendSupportMessage(threadId, body, files = []) {
  const cleanBody = String(body || "").trim();

  if (files.length > 0) {
    const formData = new FormData();
    formData.append("body", cleanBody);

    files.forEach((file) => {
      formData.append("images[]", file);
    });

    const data = await requestJson(
      `${THREADS_URL}/${threadId}/messages`,
      {
        method: "POST",
        body: formData,
      }
    );

    return data?.message || null;
  }

  const data = await requestJson(`${THREADS_URL}/${threadId}/messages`, {
    method: "POST",
    body: JSON.stringify({
      body: cleanBody,
      image_signed_ids: [],
    }),
  });

  return data?.message || null;
}
