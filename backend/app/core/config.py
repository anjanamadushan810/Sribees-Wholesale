from pathlib import Path

from pydantic import SecretStr, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str
    media_root: Path = Path("media")
    admin_username: str = ""
    admin_password: SecretStr = SecretStr("")

    @field_validator("database_url")
    @classmethod
    def use_psycopg(cls, value: str) -> str:
        """Accept the plain URL that hosting providers give out."""
        for prefix in ("postgresql://", "postgres://"):
            if value.startswith(prefix):
                return "postgresql+psycopg://" + value.removeprefix(prefix)
        return value


settings = Settings()
