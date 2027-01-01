'use strict';

exports.bindaddress = '0.0.0.0';
exports.port = 8000;
exports.backdoor = false;
exports.consoleips = [];
exports.repl = false;
exports.watchconfig = false;

if (process.env.SHOWDOWN_POSTGRES_ENABLED === '1') {
	const required = [
		'SHOWDOWN_DB_HOST',
		'SHOWDOWN_DB_NAME',
		'SHOWDOWN_DB_USER',
		'SHOWDOWN_DB_PASSWORD',
	];

	for (const name of required) {
		if (!process.env[name]) {
			throw new Error(`${name} is required when PostgreSQL team storage is enabled`);
		}
	}
	if (process.env.SHOWDOWN_DB_PASSWORD.startsWith('CHANGE_ME')) {
		throw new Error('SHOWDOWN_DB_PASSWORD must be replaced before PostgreSQL team storage is enabled');
	}

	exports.usepostgres = {
		host: process.env.SHOWDOWN_DB_HOST,
		port: Number(process.env.SHOWDOWN_DB_PORT || 5432),
		database: process.env.SHOWDOWN_DB_NAME,
		user: process.env.SHOWDOWN_DB_USER,
		password: process.env.SHOWDOWN_DB_PASSWORD,
	};
	exports.usepostgresteams = 'autoconfirmed';
}
