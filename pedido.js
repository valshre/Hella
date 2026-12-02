$pedido = @{
    usuario_id = $ID_DE_B
    zona_domicilio = "PRUEBA"
    numero_comensales = 1
    notas_especiales = "PRUEBA-AUDITORIA"
    items = @(
        @{
            platillo_id = 1
            cantidad = 1
            precio_unitario = 0.01
        }
    )
}

$pedidoJson = $pedido | ConvertTo-Json -Depth 5 -Compress

Set-Content -Path pedido.json -Value $pedidoJson -Encoding Ascii