const express = require('express');
const pino = require('pino');
const logger = pino();
const app = express();

app.get('/', (req, res) => {
  logger.info('received request at service-b');
  // simulate work
  const delay = Math.random() * 200;
  setTimeout(() => {
    res.json({ msg: 'hello from service-b', latency: delay.toFixed(2) });
  }, delay);
});

app.get('/metrics', (req, res) => {
  res.set('Content-Type', 'text/plain');
  res.send('# HELP request_dummy_b A dummy metric\nrequest_dummy_b 1\n');
});

const port = 3000;
app.listen(port, () => logger.info(`service-b listening on ${port}`));
