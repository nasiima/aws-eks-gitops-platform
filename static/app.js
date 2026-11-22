const $ = (id) => document.getElementById(id);
async function updateStatus() {
  $('message').textContent = 'Checking application API…';
  try {
    const response = await fetch('/health', {cache: 'no-store'});
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const health = await response.json();
    const statusResponse = await fetch('/api/status', {cache: 'no-store'});
    if (!statusResponse.ok) throw new Error(`HTTP ${statusResponse.status}`);
    const data = await statusResponse.json();
    $('health').textContent = health.status === 'healthy' ? 'Operational' : 'Degraded';
    $('dot').className = health.status === 'healthy' ? 'dot ok' : 'dot bad';
    $('message').textContent = data.message;
    $('environment').textContent = data.environment;
    $('version').textContent = data.version;
    $('timestamp').textContent = new Date(data.timestamp).toLocaleString('en-GB', {timeZone:'UTC', dateStyle:'medium', timeStyle:'medium'}) + ' UTC';
  } catch(error) {
    $('health').textContent = 'Unavailable';
    $('dot').className = 'dot bad';
    $('message').textContent = 'Could not reach the application API';
    $('timestamp').textContent = new Date().toISOString();
  }
}
$('refresh').addEventListener('click', updateStatus);
updateStatus();
