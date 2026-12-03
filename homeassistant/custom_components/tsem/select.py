"""Mode select: all four modes of the controller (exit = exit node, split, direct, blocked).

Shows the DESIRED mode; the attributes `reached` and `state` and the sensors show what the controller verified. The values are
the same as in the operating-mode sensor. Choosing `direct` sends `confirm` (DIRECT turns the protection off), exactly like the
OFF action of the mode switch: a dashboard that wants a "are you sure" step has to ask before it calls the action.
"""
from __future__ import annotations

from typing import Any

from homeassistant.components.select import SelectEntity
from homeassistant.exceptions import HomeAssistantError

from .api import TsemError
from .const import DOMAIN
from .entity import TsemEntity

MODES = ["exit", "split", "direct", "blocked"]


async def async_setup_entry(hass, entry, async_add_entities) -> None:
    async_add_entities([TsemModeSelect(hass.data[DOMAIN][entry.entry_id])])


class TsemModeSelect(TsemEntity, SelectEntity):
    _attr_name = "Mode"
    _attr_icon = "mdi:shield-half-full"
    _attr_options = MODES
    _attr_translation_key = "mode"

    def __init__(self, coordinator) -> None:
        super().__init__(coordinator, "mode_select")

    @property
    def current_option(self) -> str | None:
        mode = self.derived.get("desired_mode")
        return mode if mode in MODES else None  # no valid mode saved: unknown

    @property
    def extra_state_attributes(self) -> dict[str, Any]:
        d = self.derived
        return {"reached": d.get("reached"), "state": d.get("state"), "active_exit_node": d.get("active_exit_node"),
                "kill_switch": d.get("kill_switch"), "error": d.get("error")}

    async def async_select_option(self, option: str) -> None:
        if option not in MODES:
            raise HomeAssistantError(f"TSEM: unknown mode {option!r}")
        try:
            reply = await self.coordinator.client.set_mode(option, confirm=(option == "direct"))
        except TsemError as err:
            raise HomeAssistantError(f"TSEM: {err}") from err
        if isinstance(reply.get("status"), dict):
            self.coordinator.adopt_status(reply["status"])
        else:
            await self.coordinator.async_request_refresh()
