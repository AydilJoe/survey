// One JSON request with a time limit, and an error that says what went wrong
// without a key, a token or a response body in it.

const TIMEOUT_MS = 10000;

class SourceError extends Error {
  constructor(message, notSetUp = false) {
    super(message);
    this.notSetUp = notSetUp;
  }
}

async function getJson(url, init = {}) {
  const host = new URL(url).host;
  let r;
  try {
    r = await fetch(url, { ...init, signal: AbortSignal.timeout(TIMEOUT_MS) });
  } catch (_) {
    throw new SourceError(`${host} did not answer`);
  }
  if (!r.ok) {
    const e = new SourceError(`${host} answered ${r.status}`);
    e.status = r.status;
    throw e;
  }
  try { return await r.json(); } catch (_) { throw new SourceError(`${host} sent no JSON`); }
}

module.exports = { getJson, SourceError };
