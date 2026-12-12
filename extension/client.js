'use strict';

const { createConnection } = require('node:net');
const { tmpdir } = require('node:os');
const { join } = require('node:path');

const endpoint = join(tmpdir(), 'code-project-overlay', 'bridge.sock');

function request(action, id) {
  return new Promise((resolve, reject) => {
    const socket = createConnection({ path: endpoint });
    let reply = '';
    socket.setEncoding('utf8');
    socket.setTimeout(4000);
    socket.once('connect', () => socket.write(JSON.stringify({ action, id }) + '\n'));
    socket.once('timeout', () => socket.destroy(new Error('The desktop app did not respond.')));
    socket.once('error', reject);
    socket.once('close', () => reject(new Error('The desktop app closed the connection.')));
    socket.on('data', chunk => {
      reply += chunk;
      if (reply.length > 1024 * 1024) {
        socket.destroy(new Error('The desktop app returned an oversized response.'));
        return;
      }
      const newline = reply.indexOf('\n');
      if (newline === -1) return;
      try {
        const response = JSON.parse(reply.slice(0, newline));
        if (typeof response.error === 'string') reject(new Error(response.error));
        else resolve(response);
      } catch (error) {
        reject(error);
      } finally {
        socket.destroy();
      }
    });
  });
}

function isDisconnected(error) {
  return error.code === 'ENOENT' || error.code === 'ECONNREFUSED';
}

module.exports = { request, isDisconnected };
