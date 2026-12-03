$ErrorActionPreference = "SilentlyContinue"
$key = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InBxdmx3Y3FmanFydWtndndmaG5oIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODI5MjQ5MzYsImV4cCI6MjA5ODUwMDkzNn0.F1AYU6R5ri3DnZEdfsHA9dTRbZXEpNdjalZWd5nfWp8"
$headers = @{ "apikey" = $key; "Authorization" = "Bearer $key" }
Invoke-RestMethod -Uri "https://pqvlwcqfjqrukgvwfhnh.supabase.co/rest/v1/user_preferences?select=username&limit=1" -Headers $headers -TimeoutSec 15 | Out-Null
