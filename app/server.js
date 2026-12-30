
const http = require('http');

const PORT = process.env.PORT || 3000;

function createServer() {
    return http.createServer((req, res) => {

        if (req.url === '/') {
            res.writeHead(200, {
                'Content-Type': 'text/plain'
            });

            res.end('Hello, from Azure!');
            return;
        }

        // Health check endpoint
        if (req.url === '/health') {
            res.writeHead(200, {
                'Content-Type': 'application/json'
            });

            res.end(JSON.stringify({
                status: 'healthy'
            }));
            return;
        }

        res.writeHead(404, {
            'Content-Type': 'text/plain'
        });

        res.end('Not Found');
    });
}

if (require.main === module) {
    createServer().listen(PORT, '127.0.0.1', () => {
        console.log(`Server running on port ${PORT}`);
    });
}

module.exports = { createServer };
