from urllib.parse import urlparse

import httpx

from app.ai.base import StructuredAIProvider, T
from app.ai.schemas import AIInterpretationError


class NativeLocalAIProvider(StructuredAIProvider):
    """Calls OPAL's loopback-only Swift inference bridge; never sends prompts to a cloud."""

    def __init__(self, base_url: str, timeout_seconds: float = 300.0) -> None:
        parsed = urlparse(base_url)
        if (
            parsed.scheme != "http"
            or parsed.hostname not in {"127.0.0.1", "localhost", "::1"}
            or parsed.username
            or parsed.password
        ):
            raise ValueError("The native AI endpoint must be an HTTP loopback address.")

        self.base_url = base_url.rstrip("/")
        self.timeout_seconds = timeout_seconds

    async def generate_structured(
        self, *, system_prompt: str, user_prompt: str, output_model: type[T]
    ) -> T:
        payload = {
            "messages": [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_prompt},
            ],
            "max_tokens": 1200,
            "temperature": 0.1,
        }
        try:
            async with httpx.AsyncClient(timeout=self.timeout_seconds) as client:
                response = await client.post(
                    f"{self.base_url}/v1/chat/completions",
                    json=payload,
                )
                response.raise_for_status()
                body = response.json()

            choices = body.get("choices", [])
            content = choices[0].get("message", {}).get("content") if choices else None
            if not isinstance(content, str) or not content.strip():
                raise ValueError("The native model returned an empty response.")
            return output_model.model_validate_json(content)
        except httpx.HTTPStatusError as exc:
            detail = exc.response.text[:1000] or exc.response.reason_phrase
            raise AIInterpretationError(
                f"OPAL's on-device AI returned HTTP {exc.response.status_code}: {detail}"
            ) from exc
        except (httpx.HTTPError, KeyError, IndexError, TypeError, ValueError) as exc:
            raise AIInterpretationError(f"OPAL's on-device AI failed: {exc}") from exc
