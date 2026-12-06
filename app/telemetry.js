// Loaded before server.js with: node --require ./telemetry.js server.js
// OpenTelemetry starts first, so it can hook Node's http module before the app uses it.
const { useMicrosoftOpenTelemetry } = require('@microsoft/opentelemetry');

const connectionString = process.env.APPLICATIONINSIGHTS_CONNECTION_STRING;

useMicrosoftOpenTelemetry({
  samplingRatio: 1.0,  // keep every request in the proof of concept, so SLI numbers are exact
  tracesPerSecond: 0,  // turn off the default limit of 5 traces per second
  instrumentationOptions: {
    // Send console output to Application Insights as logs, but only in Azure:
    // locally the terminal exporter itself writes with console, which would loop.
    console: { enabled: Boolean(connectionString) },
  },
  // In Azure: send to Azure Monitor. Locally (no connection string): print to the terminal.
  ...(connectionString
    ? { azureMonitor: { azureMonitorExporterOptions: { connectionString } } }
    : { enableConsoleExporters: true }),
});
