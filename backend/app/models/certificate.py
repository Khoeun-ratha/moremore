import secrets


def generate_certificate_number() -> str:
    return f"CERT-{secrets.token_hex(6).upper()}"
