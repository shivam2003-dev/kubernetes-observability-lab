const express = require('express');
const axios = require('axios');
const pino = require('pino');

const logger = pino();
const app = express();

app.get('/', async (req, res) => {
  logger.info('received request at service-a');
  try {
    // Call service-b
    const start = Date.now();
    const r = await axios.get('http://service-b');
    const duration = Date.now() - start;
    logger.info({ duration }, 'called service-b');
    res.json({ msg: 'hello from service-a', serviceB: r.data });
  } catch (err) {
    logger.error(err, 'error calling service-b');
    res.status(500).json({ error: 'failed' });
  }
});

app.get('/metrics', (req, res) => {
  // expose dummy metrics for Prometheus
  res.set('Content-Type', 'text/plain');
  res.send('# HELP request_dummy A dummy metric\nrequest_dummy 1\n');
});

const port = 3000;
app.listen(port, () => logger.info(`service-a listening on ${port}`));
