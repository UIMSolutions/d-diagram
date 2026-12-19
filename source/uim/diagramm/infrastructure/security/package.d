/// Security utilities: response headers, same-origin check for form posts, API token check.
module uim.diagramm.infrastructure.security;

import std.algorithm : startsWith;
import std.digest : secureEqual;

import vibe.http.server;

/// Conservative security headers for HTML responses.
void addSecurityHeaders(HTTPServerResponse res)
{
	res.headers["X-Content-Type-Options"] = "nosniff";
	res.headers["X-Frame-Options"] = "SAMEORIGIN";
	res.headers["Referrer-Policy"] = "same-origin";
	res.headers["Content-Security-Policy"] = "default-src 'self'; img-src 'self' data: blob:; "
		~ "style-src 'self' 'unsafe-inline'; script-src 'self'; font-src 'self'";
}

/// Rejects state-changing browser requests from foreign origins (CSRF protection).
bool isSameOrigin(HTTPServerRequest req)
{
	if (req.method == HTTPMethod.GET || req.method == HTTPMethod.HEAD)
		return true;
	auto origin = req.headers.get("Origin", "");
	if (!origin.length || origin == "null")
		return true; // non-browser clients, WebView file contexts
	auto host = req.headers.get("Host", "");
	return origin == "http://" ~ host || origin == "https://" ~ host;
}

/// Checks `Authorization: Bearer <token>` when a token is configured.
bool hasValidToken(HTTPServerRequest req, string token)
{
	if (!token.length)
		return true;
	auto h = req.headers.get("Authorization", "");
	return h.startsWith("Bearer ") && secureEqual(h[7 .. $], token);
}
