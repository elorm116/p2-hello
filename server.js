const express = require('express');
const app = express();

app.get('/', (req, res) => res.send(`hello from pid ${process.pid}\n`));
app.get('/health', (req, res) => res.json({ status: 'ok' }));

const server = app.listen(3000, () => console.log('listening on 3000, pid', process.pid));

process.on('SIGTERM', () => {
  console.log('v2 here...i just got SIGTERM, closing');
  server.close(() => process.exit(0));
});
