"""Shared test setup.

The default suite must be deterministic regardless of a developer's local ``.env``. Real environment
variables take precedence over ``.env`` in ``pydantic-settings``, so these values pin the test run to
the ``test`` environment and a quiet log level. Nothing here requires a credential or network access.
"""

import os

os.environ["APP_ENV"] = "test"
os.environ.setdefault("LOG_LEVEL", "WARNING")
# Obvious placeholder, not a real credential. Startup now requires the Places key, and the suite
# never makes a provider call, so the value only satisfies configuration.
os.environ["GEOAPIFY_PLACES_API_KEY"] = "test-placeholder-not-a-real-key"
# Keep the app's optional AI client disabled in tests; Identify endpoint tests inject a fake.
os.environ["AI_API_KEY"] = ""
