import pytest

from app.ai.providers.native_local import NativeLocalAIProvider


def test_native_local_provider_accepts_loopback_endpoint():
    provider = NativeLocalAIProvider("http://127.0.0.1:8765/")
    assert provider.base_url == "http://127.0.0.1:8765"


@pytest.mark.parametrize(
    "url",
    [
        "https://127.0.0.1:8765",
        "http://192.168.1.10:8765",
        "http://example.com:8765",
        "http://user:password@127.0.0.1:8765",
    ],
)
def test_native_local_provider_rejects_non_loopback_or_credentialed_endpoint(url):
    with pytest.raises(ValueError, match="loopback"):
        NativeLocalAIProvider(url)
