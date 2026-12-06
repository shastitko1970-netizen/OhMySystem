#pragma once

#include <optional>

// Empty means the current registration could not be changed or queried.
std::optional<bool> StartupAtLogin(std::optional<bool> enable = std::nullopt);
void MigrateStartupAtLogin();
