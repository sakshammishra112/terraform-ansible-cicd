const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createServer } = require('./server');

function withServer(fn) {
    return new Promise((resolve, reject) => {
        const server = createServer();
        server.listen(0, '127.0.0.1', async () => {
            try {
                const { port } = server.address();
                await fn(`http://127.0.0.1:${port}`);
                resolve();
            } catch (err) {
                reject(err);
            } finally {
                server.close();
            }
        });
    });
}

test('GET / returns 200 and the greeting', async () => {
    await withServer(async (baseUrl) => {
        const res = await fetch(`${baseUrl}/`);
        assert.equal(res.status, 200);
        assert.equal(res.headers.get('content-type'), 'text/plain');
        assert.equal(await res.text(), 'Hello, from Azure!');
    });
});

test('GET /health returns a healthy status', async () => {
    await withServer(async (baseUrl) => {
        const res = await fetch(`${baseUrl}/health`);
        assert.equal(res.status, 200);
        assert.equal(res.headers.get('content-type'), 'application/json');
        assert.deepEqual(await res.json(), { status: 'healthy' });
    });
});

test('GET /unknown-route returns 404', async () => {
    await withServer(async (baseUrl) => {
        const res = await fetch(`${baseUrl}/unknown-route`);
        assert.equal(res.status, 404);
        assert.equal(await res.text(), 'Not Found');
    });
});
