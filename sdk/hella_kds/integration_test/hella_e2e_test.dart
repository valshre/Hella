import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:hella_kds/widgets/tv_widgets.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  tearDown(limpiarPedidosDePrueba);

  group('Caja negra / E2E — app HELLA Cocina', () {
    // BEGIN RF-01
    testWidgets('RF-01 Login exitoso como Chef muestra el tablero de comandas',
        (t) async {
      await launchApp(t);
      await loginComoChef(t);

      await esperarTablero(t);
      expect(find.text('Entrar'), findsNothing);
    });
    // END RF-01

    // BEGIN RF-02
    testWidgets(
        'RF-02 Login con campos vacíos muestra el aviso de datos obligatorios',
        (t) async {
      await launchApp(t);
      await esperar(t, find.text('Entrar'));

      await tocar(t, find.text('Entrar'));

      expect(find.text('Ingresa tu correo y contraseña.'), findsOneWidget);
      expect(find.text('Salir'), findsNothing);
    });
    // END RF-02

    // BEGIN RF-03
    testWidgets(
        'RF-03 Login con un correo sin formato válido muestra el aviso de correo inválido',
        (t) async {
      await launchApp(t);
      await esperar(t, find.text('Entrar'));
      await escribir(t, 0, 'correo-invalido');
      await escribir(t, 1, 'Secreta123');

      await tocar(t, find.text('Entrar'));

      expect(find.text('Ingresa un correo válido.'), findsOneWidget);
    });
    // END RF-03

    // BEGIN RF-04
    testWidgets(
        'RF-04 Login con contraseña incorrecta muestra el error del servidor y permanece en el login',
        (t) async {
      await launchApp(t);
      await esperar(t, find.text('Entrar'));
      await escribir(t, 0, chefEmail);
      await escribir(t, 1, 'contraseña-equivocada-123');

      await tocar(t, find.text('Entrar'));

      await esperar(t, find.text('El correo o la contraseña son incorrectos.'),
          timeout: coldStart);
      expect(find.text('Salir'), findsNothing);
    });
    // END RF-04

    // BEGIN RF-05
    testWidgets(
        'RF-05 Login con cuenta suspendida muestra el aviso de cuenta suspendida',
        (t) async {
      await launchApp(t);
      await loginComoChef(t,
          email: suspendidoEmail, password: suspendidoPassword);

      await esperar(
          t,
          find.text(
              'Tu cuenta ha sido suspendida. Contacta a un administrador.'),
          timeout: coldStart);
      expect(find.text('Salir'), findsNothing);
    }, skip: suspendidoEmail.isEmpty);
    // END RF-05

    // BEGIN RF-06
    testWidgets('RF-06 El buscador del tablero filtra los pedidos por zona',
        (t) async {
      final zonaA = zonaUnica('RF06-A');
      final zonaB = zonaUnica('RF06-B');
      final a = await crearPedidoApi(zona: zonaA);
      final b = await crearPedidoApi(zona: zonaB);
      await launchApp(t);
      await loginComoChef(t);
      await esperarTablero(t);

      await escribir(t, 0, zonaA);

      await esperar(t, find.text('#$a'), timeout: coldStart);
      expect(find.text('#$b'), findsNothing);
    });
    // END RF-06

    // BEGIN RF-07
    testWidgets(
        'RF-07 «Comenzar» cambia el pedido a En preparación y lo guarda en el servidor',
        (t) async {
      final zona = zonaUnica('RF07');
      final id = await crearPedidoApi(zona: zona);
      await launchApp(t);
      await loginComoChef(t);
      await esperarTablero(t);
      await escribir(t, 0, zona);
      await esperar(t, find.text('#$id'), timeout: coldStart);

      await tocar(t, find.text('Comenzar'));

      await esperar(t, find.text('Marcar completado'));
      expect(
          await esperarApi(
              () async => await estadoActivoApi(id) == 'En preparación'),
          isTrue);
    });
    // END RF-07

    // BEGIN RF-08
    testWidgets(
        'RF-08 «Marcar completado» retira el pedido del tablero y lo registra en el historial',
        (t) async {
      final zona = zonaUnica('RF08');
      final id = await crearPedidoApi(zona: zona);
      await launchApp(t);
      await loginComoChef(t);
      await esperarTablero(t);
      await escribir(t, 0, zona);
      await esperar(t, find.text('#$id'), timeout: coldStart);
      await tocar(t, find.text('Comenzar'));
      await esperar(t, find.text('Marcar completado'));

      await tocar(t, find.text('Marcar completado'));

      // Desaparece del tablero activo
      expect(find.text('#$id'), findsNothing);

      // Navegación formal desde el menú lateral hacia Historial
      await irA(t, navHistorial);
      await esperar(t, find.text('#$id'), timeout: coldStart);
      expect(find.text('#$id'), findsOneWidget);
    });
    // END RF-08

    // BEGIN RF-09
    testWidgets(
        'RF-09 El botón «Receta» de una comanda abre la ficha técnica del platillo',
        (t) async {
      final zona = zonaUnica('RF09');
      final id = await crearPedidoApi(zona: zona);
      await launchApp(t);
      await loginComoChef(t);
      await esperarTablero(t);
      await escribir(t, 0, zona);
      await esperar(t, find.text('#$id'), timeout: coldStart);

      // Localizamos la tarjeta específica del pedido y dentro de ella el botón "Receta" del platillo
      final cardFinder = find.ancestor(
        of: find.text('#$id'),
        matching: find.byType(Container),
      );

      final recetaBtn = find
          .descendant(
            of: cardFinder,
            matching: find.widgetWithText(TvButton, 'Receta'),
          )
          .first;

      await t.scrollUntilVisible(recetaBtn, 100);
      await tocar(t, recetaBtn);

      await esperar(t, find.byType(Dialog), timeout: coldStart);
    });
    // END RF-09

    // BEGIN RF-10
    testWidgets(
      'RF-10 - El chef puede deshabilitar un platillo del menú',
      (WidgetTester t) async {
        final platillo = await primerPlatilloDisponibleApi();
        final id = platillo['id'] as int;
        final nombre = platillo['nombre'] as String;

        await launchApp(t);
        await loginComoChef(t);
        await esperarTablero(t);

        await irA(t, navMenu);

        await esperar(
          t,
          find.text('Disponibilidad del menú'),
        );

        final nombreFinder = find.text(nombre);

        await esperar(
          t,
          nombreFinder,
          timeout: coldStart,
        );

        final filaFinder = find.ancestor(
          of: nombreFinder,
          matching: find.byType(Row),
        );

        final fila = filaFinder.first;

        try {
          final botonDeshabilitar = find
              .descendant(
                of: fila,
                matching: find.text('Deshabilitar'),
              )
              .first;

          await tocar(t, botonDeshabilitar);

          await esperar(
            t,
            find.descendant(
              of: fila,
              matching: find.text('Habilitar'),
            ),
          );

          expect(
            await esperarApi(
              () async => !await platilloDisponibleApi(id),
            ),
            isTrue,
          );
        } finally {
          await fijarDisponibilidadApi(id, true);
        }
      },
    );
    // END RF-10

    // BEGIN RF-11
    testWidgets(
        'RF-11 El Historial muestra el pedido completado y el filtro por prioridad lo oculta/muestra',
        (t) async {
      final id =
          await crearPedidoApi(zona: zonaUnica('RF11'), prioridad: 'Alta');
      await cambiarEstadoApi(id, 'Completado');
      await launchApp(t);
      await loginComoChef(t);
      await esperarTablero(t);

      await irA(t, navHistorial);
      await esperar(t, find.text('#$id'), timeout: coldStart);

      await tocar(t, find.widgetWithText(TvChip, 'Alta'));
      expect(find.text('#$id'), findsOneWidget);

      await tocar(t, find.widgetWithText(TvChip, 'Todas'));
      expect(find.text('#$id'), findsOneWidget);
    });
    // END RF-11

    // BEGIN RF-12
    testWidgets(
        'RF-12 En Recetas se busca un platillo y su tarjeta abre la ficha técnica',
        (t) async {
      final nombre = await platilloConRecetaApi();
      await launchApp(t);
      await loginComoChef(t);
      await esperarTablero(t);
      await irA(t, navRecetas);
      await esperar(
          t, find.text('Consulta las fichas técnicas de cada platillo.'));

      await esperar(t, find.text(nombre), timeout: coldStart);

      await escribir(t, 0, nombre);

      final cardFinder = find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == nombre);

      await tocar(t, cardFinder.last);

      await esperar(t, find.byType(Dialog), timeout: coldStart);
    });
    // END RF-12

    // BEGIN RF-13
    testWidgets('RF-13 «Salir» cierra la sesión y regresa al login', (t) async {
      await launchApp(t);
      await loginComoChef(t);
      await esperarTablero(t);

      await tocar(t, find.text('Salir'));

      await esperar(t, find.text('Entrar'));
      expect(find.text('Salir'), findsNothing);
    });
    // END RF-13

    // BEGIN E2E-14
    testWidgets(
      'E2E-14 - El chef completa una comanda urgente y aparece en el historial',
      (WidgetTester t) async {
        final zona = zonaUnica('E2E14');

        final id = await crearPedidoApi(
          zona: zona,
          prioridad: 'Urgente',
        );

        await launchApp(t);
        await loginComoChef(t);
        await esperarTablero(t);

        await escribir(t, 0, zona);

        await esperar(
          t,
          find.text('#$id'),
          timeout: coldStart,
        );

        await tocar(
          t,
          find.text('Comenzar'),
        );

        await esperar(
          t,
          find.text('Marcar completado'),
        );

        await tocar(
          t,
          find.text('Marcar completado'),
        );

        // Desaparece del tablero activo
        expect(find.text('#$id'), findsNothing);

        // Navegación completa hacia el historial por el menú lateral
        await irA(t, navHistorial);

        await esperar(
          t,
          find.text('#$id'),
          timeout: coldStart,
        );

        expect(find.text('#$id'), findsOneWidget);
        expect(
          await enHistorialApi(id),
          isTrue,
        );
      },
    );
    // END E2E-14
  });
}
