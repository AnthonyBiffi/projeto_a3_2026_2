-- =====================================================================
-- MedClinic CRM - Carga inicial de dados de teste (DML)
-- Executar no SQL Editor do Supabase após rodar as migrações 001 a 006
-- Contagens esperadas ao final:
--   doctors = 3 | doctor_schedules = 4 | patients = 3 | appointments = 3
-- =====================================================================

begin;

-- 1. Inserção de 3 médicos
insert into public.doctors (id, name, email, specialty, phone, crm, appointment_type, active)
values
  (
    '11111111-1111-4111-8111-111111111101',
    'Dra. Mariana Costa',
    'mariana.costa@medclinic.test',
    'Cardiologia',
    '11987654321',
    'CRM-SP 145820',
    'ambas',
    true
  ),
  (
    '11111111-1111-4111-8111-111111111102',
    'Dr. Rafael Almeida',
    'rafael.almeida@medclinic.test',
    'Ortopedia',
    '11976543210',
    'CRM-SP 189341',
    'presencial',
    true
  ),
  (
    '11111111-1111-4111-8111-111111111103',
    'Dra. Camila Nogueira',
    'camila.nogueira@medclinic.test',
    'Dermatologia',
    '11965432109',
    'CRM-SP 203415',
    'online',
    true
  )
on conflict (id) do nothing;

-- 2. Inserção de 4 blocos de agenda semanal (weekday: 0 = domingo ... 6 = sábado)
insert into public.doctor_schedules (id, doctor_id, weekday, start_time, end_time, appointment_duration, break_interval)
values
  -- Dra. Mariana Costa: segunda (1) e quarta (3)
  (
    '22222222-2222-4222-8222-222222222201',
    '11111111-1111-4111-8111-111111111101',
    1,
    '08:00',
    '12:00',
    30,
    10
  ),
  (
    '22222222-2222-4222-8222-222222222202',
    '11111111-1111-4111-8111-111111111101',
    3,
    '14:00',
    '18:00',
    30,
    10
  ),
  -- Dr. Rafael Almeida: terça (2)
  (
    '22222222-2222-4222-8222-222222222203',
    '11111111-1111-4111-8111-111111111102',
    2,
    '09:00',
    '13:00',
    40,
    10
  ),
  -- Dra. Camila Nogueira: quinta (4)
  (
    '22222222-2222-4222-8222-222222222204',
    '11111111-1111-4111-8111-111111111103',
    4,
    '13:00',
    '17:00',
    30,
    0
  )
on conflict (id) do nothing;

-- 3. Inserção de 3 pacientes
insert into public.patients (id, name, cpf, birth_date, email, phone)
values
  (
    '33333333-3333-4333-8333-333333333301',
    'Lucas Pereira Santos',
    '12345678901',
    '1995-04-12',
    'lucas.pereira@paciente.test',
    '11991234567'
  ),
  (
    '33333333-3333-4333-8333-333333333302',
    'Beatriz Oliveira Lima',
    '23456789012',
    '1988-09-25',
    'beatriz.lima@paciente.test',
    '11992345678'
  ),
  (
    '33333333-3333-4333-8333-333333333303',
    'Gabriel Souza Martins',
    '34567890123',
    '2001-11-03',
    'gabriel.martins@paciente.test',
    '11993456789'
  )
on conflict (id) do nothing;

-- 4. Inserção de 3 consultas (1 realizada, 1 agendada e 1 cancelada, alinhadas aos dias da agenda)
insert into public.appointments (
  id, patient_id, doctor_id, appointment_date, start_time, end_time, appointment_type, symptoms, status
)
values
  (
    '44444444-4444-4444-8444-444444444401',
    '33333333-3333-4333-8333-333333333301',
    '11111111-1111-4111-8111-111111111101',
    -- Segunda-feira passada (weekday = 1)
    current_date - (((extract(dow from current_date)::int - 1 + 7) % 7) + 7),
    '08:00',
    '08:30',
    'presencial',
    'Dor leve no peito ao praticar atividade física e sensação de cansaço.',
    'realizada'
  ),
  (
    '44444444-4444-4444-8444-444444444402',
    '33333333-3333-4333-8333-333333333302',
    '11111111-1111-4111-8111-111111111102',
    -- Próxima terça-feira (weekday = 2)
    current_date + (((2 - extract(dow from current_date)::int + 7) % 7) + 7),
    '09:00',
    '09:40',
    'presencial',
    'Dor persistente no joelho direito após corrida há cerca de duas semanas.',
    'agendada'
  ),
  (
    '44444444-4444-4444-8444-444444444403',
    '33333333-3333-4333-8333-333333333303',
    '11111111-1111-4111-8111-111111111103',
    -- Próxima quinta-feira (weekday = 4)
    current_date + (((4 - extract(dow from current_date)::int + 7) % 7) + 7),
    '13:00',
    '13:30',
    'online',
    'Manchas avermelhadas no antebraço direito sem coceira há cinco dias.',
    'cancelada'
  )
on conflict (id) do nothing;

commit;

-- Conferência das contagens esperadas (3 médicos, 4 blocos de agenda, 3 pacientes, 3 consultas)
select
  (select count(*) from public.doctors)          as total_medicos,
  (select count(*) from public.doctor_schedules) as total_blocos_agenda,
  (select count(*) from public.patients)         as total_pacientes,
  (select count(*) from public.appointments)     as total_consultas;