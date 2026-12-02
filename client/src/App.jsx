import React from "react";
import { Routes, Route, Navigate } from "react-router-dom";
import PortalLayout from "./portal/PortalLayout";
import Dashboard from "./portal/pages/Dashboard";
import Login from "./portal/pages/Login";
import UserShow from "./portal/pages/UserShow";
import DeleteAccount from "./portal/pages/DeleteAccount";
import TermsConditions from "./portal/pages/TermsConditions";

export default function App() {
  return (
    <Routes>
      <Route path="/" element={<PortalLayout />}>
        <Route index element={<Navigate to="/login" replace />} />
        <Route path="login" element={<Login />} />
        <Route path="dashboard" element={<Dashboard />} />
        <Route path="users/:id" element={<UserShow />} />
        <Route path="delete-account" element={<DeleteAccount />} />
        <Route path="terms" element={<TermsConditions />} />
      </Route>

      <Route path="*" element={<Navigate to="/login" replace />} />
    </Routes>
  );
}