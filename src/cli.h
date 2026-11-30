#pragma once

#include <QStringList>

class Backend;

// Headless CLI handler for `omastudio status|profile|set [--json]`.
// Returns -1 when GUI mode should be launched, or a process exit code (0 or 1).
namespace Cli {

bool isCliInvocation(const QStringList &args);
int run(const QStringList &args, Backend *backend = nullptr, QString *stdoutCapture = nullptr,
        QString *stderrCapture = nullptr);

} // namespace Cli
