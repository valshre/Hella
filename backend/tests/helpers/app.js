import express from 'express';
import authRoutes from '../../authRoutes.js';
import routes from '../../routes.js';

// Ajusta estos prefijos si en tu server.js/app.js montas los routers en otra ruta.
export const AUTH_PREFIX = process.env.AUTH_PREFIX || '/api';
export const SDK_PREFIX = process.env.SDK_PREFIX || '/sdk';

export function buildApp() {
  const app = express();
  app.use(express.json());
  app.use(AUTH_PREFIX, authRoutes);
  app.use(SDK_PREFIX, routes);
  return app;
}
