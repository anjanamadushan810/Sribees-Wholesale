import uuid
from pathlib import Path
from typing import Self

from pydantic import SecretStr, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str
    media_root: Path = Path("media")
    admin_username: str = ""
    admin_password: SecretStr = SecretStr("")
    # Sribees Online's address inside the server; empty means only our own products.
    online_api_url: str = ""
    online_token: SecretStr = SecretStr("")
    online_branch_id: uuid.UUID | None = None

    @model_validator(mode="after")
    def online_is_complete(self) -> Self:
        if self.online_api_url and not (self.online_token and self.online_branch_id):
            raise ValueError("ONLINE_API_URL also needs ONLINE_TOKEN and ONLINE_BRANCH_ID")
        return self

    @field_validator("database_url")
    @classmethod
    def use_psycopg(cls, value: str) -> str:
        """Accept the plain URL that hosting providers give out."""
        for prefix in ("postgresql://", "postgres://"):
            if value.startswith(prefix):
                return "postgresql+psycopg://" + value.removeprefix(prefix)
        return value


settings = Settings()
