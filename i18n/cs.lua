-- Xact servo monitor: České texty
-- Covers the configuration page, the "no sensors" message and the context menu.
--
-- To add a language, copy this file to <locale>.lua in this folder, using the
-- locale code Ethos reports (for example de.lua, fr.lua, es.lua, it.lua), and
-- translate the values on the right. Keep the keys on the left unchanged.
-- Texts that are missing in a translation fall back to English.

return {
  current_warning = "Varování proudu",
  current_alarm   = "Alarm proudu",
  current_hold    = "Čas upozornění na proud",

  unit_ampere     = " A",
  unit_seconds    = " s",

  -- shown only if the radio cannot display decimals in number fields
  note_tenths     = "Poznámka: proud zaokrouhlen na desetiny A",

  -- widget screen and context menu
  no_sensors      = "Žádné Xact senzory",
  reset           = "Reset",
}
