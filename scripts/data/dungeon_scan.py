"""The props of the built dungeons whose model can open, and the floors the client's files give at a place."""


class Client:
    """The client's files by lower-case path."""

    def __init__(self, files: dict, read):
        self.files = files
        self.read = read


def listed(client: Client, assets: dict[int, str]) -> str:
    """The list's text for the worlds of `assets`, by world id."""
    raise NotImplementedError


class Scene:
    """What a floor can be on in one world."""

    def __init__(self, client: Client, asset: str):
        raise NotImplementedError
